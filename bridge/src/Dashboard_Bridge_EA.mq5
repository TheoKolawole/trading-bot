//+------------------------------------------------------------------+
//|                                          Dashboard_Bridge_EA.mq5 |
//|     Live MT5 <-> Web Dashboard Bridge & Execution Controller     |
//|  - Streams state.json (1s), history.json, & live MFE/MAE in R    |
//|  - Executes Dashboard commands (Pause/Start, Trade, Close, BE)   |
//|  - Zero DLLs, Atomic FILE_COMMON protocol, Demo-First Safety     |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Command Center"
#property version   "1.10"
#property strict

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//--- Bridge & Execution Safety Inputs
input group "=== Dashboard Bridge Settings ==="
input int    InpTimerMs            = 250;                 // Command Poll Timer (ms)
input int    InpStateIntervalSec   = 1;                   // Live State Snapshot Interval (Seconds)
input int    InpHistoryDays        = 365;                 // Deal History Lookback Window (Days)
input string InpWatchlistCSV       = "EURUSDm,GBPUSDm,USDJPYm,USTECm,US500m,XAUUSDm"; // Priority Quote Watchlist

input group "=== Manual Trade Execution Safety Guards ==="
input bool   InpAllowLiveTrading   = false;               // SAFETY: Allow Manual Trades on REAL Account
input double InpMaxManualLots      = 2.0;                 // Max Lots Allowed Per Manual Dashboard Trade
input double InpMaxManualRiskPct   = 2.0;                 // Max Equity Risk % Allowed Per Manual Trade
input ulong  InpMaxSlippagePoints  = 30;                  // Max Deviation / Slippage (Points)
input ulong  InpMagicNumber        = 900001;              // Manual Dashboard Order Magic Number
input string InpDefaultComment     = "Dash_Manual";       // Default Manual Trade Comment
input bool   InpShowChartHUD       = true;                // Display Bridge Status HUD on Chart

//--- MFE / MAE tracking per open position
struct SPosExcursion
{
   ulong    ticket;
   string   symbol;
   ulong    magic;
   int      dir;          // +1 BUY, -1 SELL
   double   openPrice;
   double   initialSL;
   double   riskDist;     // Abs(openPrice - initialSL) or smart fallback
   double   maxFavPrice;
   double   maxAdvPrice;
   double   mfeR;
   double   maeR;
   double   mfeUsd;
   double   maeUsd;
   datetime openTime;
   datetime closedSince;
   datetime mfeTime;
   datetime maeTime;
   int      partialCount;
   double   partialRealizedPnl;
   double   entrySpreadPips;
   double   initialVol;
};

CTrade        g_trade;
SPosExcursion g_excursions[];
datetime      g_lastStateWrite  = 0;
datetime      g_lastHistorySync = 0;
int           g_lastDealsCount  = -1;
int           g_cmdsProcessed   = 0;
string        g_lastCmdSummary  = "None";
string        g_watchSymbols[];

// Known strategy magic numbers persisted in control_state.txt
const ulong   KNOWN_MAGICS[] = { 610200, 620200, 630200, 640200, 2050200, 515200, 710100, 720200, 730300, 740400 };

//+------------------------------------------------------------------+
//| Helper: Pip / Handle size for display & SL/TP calculations       |
//+------------------------------------------------------------------+
double Bridge_PipSize(const string symbol)
{
   return(BotBridge_PipSize(symbol));
}

//+------------------------------------------------------------------+
//| Helper: Normalize lot volume cleanly                             |
//+------------------------------------------------------------------+
double Bridge_NormalizeLots(const string symbol, const double rawLots)
{
   double minV  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxV  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double stepV = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(stepV <= 0.0) stepV = 0.01;

   double capped = MathMin(rawLots, MathMin(maxV, InpMaxManualLots));
   double steps  = MathFloor(capped / stepV + 1e-9);
   double norm   = steps * stepV;
   if(norm < minV) norm = minV;
   if(norm > InpMaxManualLots) norm = InpMaxManualLots;
   return(NormalizeDouble(norm, 2));
}

//+------------------------------------------------------------------+
//| Helper: Calculate Risk-% lot size for manual trades              |
//+------------------------------------------------------------------+
double Bridge_CalcRiskLots(const string symbol, const double riskPct, const double slDistPrice)
{
   if(slDistPrice <= 0.0 || riskPct <= 0.0) return(0.0);
   double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney = equity * (MathMin(riskPct, InpMaxManualRiskPct) / 100.0);
   double tickVal   = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickVal <= 0.0) tickVal = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickVal <= 0.0 || tickSize <= 0.0) return(0.0);

   double lossPerLot = (slDistPrice / tickSize) * tickVal;
   if(lossPerLot <= 0.0) return(0.0);
   return(Bridge_NormalizeLots(symbol, riskMoney / lossPerLot));
}

//+------------------------------------------------------------------+
//| Parse watchlist CSV + Market Watch symbols                       |
//+------------------------------------------------------------------+
void BuildWatchlist()
{
   ArrayResize(g_watchSymbols, 0);
   string parts[];
   int cnt = StringSplit(InpWatchlistCSV, ',', parts);
   for(int i = 0; i < cnt; i++)
   {
      string s = parts[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(StringLen(s) == 0) continue;
      if(SymbolSelect(s, true))
      {
         int n = ArraySize(g_watchSymbols);
         ArrayResize(g_watchSymbols, n + 1);
         g_watchSymbols[n] = s;
      }
   }

   // Add remaining visible Market Watch symbols up to 20 total
   int totalMW = SymbolsTotal(true);
   for(int i = 0; i < totalMW && ArraySize(g_watchSymbols) < 20; i++)
   {
      string s = SymbolName(i, true);
      bool exists = false;
      for(int j = 0; j < ArraySize(g_watchSymbols); j++)
         if(g_watchSymbols[j] == s) { exists = true; break; }
      if(!exists)
      {
         int n = ArraySize(g_watchSymbols);
         ArrayResize(g_watchSymbols, n + 1);
         g_watchSymbols[n] = s;
      }
   }
}

//+------------------------------------------------------------------+
//| Persist all pause flags to trading_bridge\control_state.txt      |
//+------------------------------------------------------------------+
void SaveControlStateToDisk()
{
   string tmp = BRIDGE_CONTROL_FILE + ".tmp";
   int fh = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   int gPause = (GlobalVariableCheck(BRIDGE_GV_PAUSE_ALL) && GlobalVariableGet(BRIDGE_GV_PAUSE_ALL) > 0.5) ? 1 : 0;
   FileWriteString(fh, StringFormat("# Persisted by Dashboard_Bridge_EA at %s\n", BotBridge_IsoTime(TimeGMT())));
   FileWriteString(fh, StringFormat("GLOBAL_PAUSE=%d\n", gPause));

   for(int i = 0; i < ArraySize(KNOWN_MAGICS); i++)
   {
      ulong m = KNOWN_MAGICS[i];
      string gv = BRIDGE_GV_PREFIX + IntegerToString((long)m);
      int p = (GlobalVariableCheck(gv) && GlobalVariableGet(gv) > 0.5) ? 1 : 0;
      FileWriteString(fh, StringFormat("MAGIC_%I64u=%d\n", m, p));
   }
   FileClose(fh);
   FileMove(tmp, FILE_COMMON, BRIDGE_CONTROL_FILE, FILE_COMMON | FILE_REWRITE);
}

//+------------------------------------------------------------------+
//| MFE / MAE Persistence & Tracking                                 |
//+------------------------------------------------------------------+
int FindExcursionIndex(const ulong ticket)
{
   for(int i = 0; i < ArraySize(g_excursions); i++)
      if(g_excursions[i].ticket == ticket) return(i);
   return(-1);
}

void LoadExcursionsFromDisk()
{
   ArrayResize(g_excursions, 0);
   if(!FileIsExist(BRIDGE_MFEMAE_FILE, FILE_COMMON)) return;
   int fh = FileOpen(BRIDGE_MFEMAE_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   while(!FileIsEnding(fh))
   {
      string line = FileReadString(fh);
      StringReplace(line, "\r", "");
      if(StringLen(line) < 10) continue;
      string cols[];
      if(StringSplit(line, ';', cols) < 11) continue;

      int n = ArraySize(g_excursions);
      ArrayResize(g_excursions, n + 1);
      g_excursions[n].ticket      = (ulong)StringToInteger(cols[0]);
      g_excursions[n].symbol      = cols[1];
      g_excursions[n].magic       = (ulong)StringToInteger(cols[2]);
      g_excursions[n].dir         = (int)StringToInteger(cols[3]);
      g_excursions[n].openPrice   = StringToDouble(cols[4]);
      g_excursions[n].initialSL   = StringToDouble(cols[5]);
      g_excursions[n].riskDist    = StringToDouble(cols[6]);
      g_excursions[n].maxFavPrice = StringToDouble(cols[7]);
      g_excursions[n].maxAdvPrice = StringToDouble(cols[8]);
      g_excursions[n].mfeR        = StringToDouble(cols[9]);
      g_excursions[n].maeR        = StringToDouble(cols[10]);
      g_excursions[n].mfeUsd             = (ArraySize(cols) > 11) ? StringToDouble(cols[11]) : 0.0;
      g_excursions[n].maeUsd             = (ArraySize(cols) > 12) ? StringToDouble(cols[12]) : 0.0;
      g_excursions[n].openTime           = (ArraySize(cols) > 13) ? (datetime)StringToInteger(cols[13]) : 0;
      g_excursions[n].closedSince        = 0;
      g_excursions[n].mfeTime            = (ArraySize(cols) > 14) ? (datetime)StringToInteger(cols[14]) : g_excursions[n].openTime;
      g_excursions[n].maeTime            = (ArraySize(cols) > 15) ? (datetime)StringToInteger(cols[15]) : g_excursions[n].openTime;
      g_excursions[n].partialCount       = (ArraySize(cols) > 16) ? (int)StringToInteger(cols[16]) : 0;
      g_excursions[n].partialRealizedPnl = (ArraySize(cols) > 17) ? StringToDouble(cols[17]) : 0.0;
      g_excursions[n].entrySpreadPips    = (ArraySize(cols) > 18) ? StringToDouble(cols[18]) : 0.0;
      g_excursions[n].initialVol         = (ArraySize(cols) > 19) ? StringToDouble(cols[19]) : 0.0;
   }
   FileClose(fh);
}

void SaveExcursionsToDisk()
{
   string tmp = BRIDGE_MFEMAE_FILE + ".tmp";
   int fh = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;
   for(int i = 0; i < ArraySize(g_excursions); i++)
   {
      SPosExcursion e = g_excursions[i];
      FileWriteString(fh, StringFormat("%I64u;%s;%I64u;%d;%.6f;%.6f;%.6f;%.6f;%.6f;%.4f;%.4f;%.2f;%.2f;%I64d;%I64d;%I64d;%d;%.2f;%.2f;%.2f\n",
         e.ticket, e.symbol, e.magic, e.dir, e.openPrice, e.initialSL, e.riskDist,
         e.maxFavPrice, e.maxAdvPrice, e.mfeR, e.maeR, e.mfeUsd, e.maeUsd, (long)e.openTime,
         (long)e.mfeTime, (long)e.maeTime, e.partialCount, e.partialRealizedPnl,
         e.entrySpreadPips, e.initialVol));
   }
   FileClose(fh);
   FileMove(tmp, FILE_COMMON, BRIDGE_MFEMAE_FILE, FILE_COMMON | FILE_REWRITE);
}

void UpdateExcursions()
{
   bool changed = false;
   int total = PositionsTotal();
   datetime nowSrv = TimeCurrent();

   for(int i = 0; i < total; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;

      string sym   = PositionGetString(POSITION_SYMBOL);
      ulong  magic = (ulong)PositionGetInteger(POSITION_MAGIC);
      int    dir   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double openP = PositionGetDouble(POSITION_PRICE_OPEN);
      double curP  = PositionGetDouble(POSITION_PRICE_CURRENT);
      double sl    = PositionGetDouble(POSITION_SL);
      double vol   = PositionGetDouble(POSITION_VOLUME);
      double prof  = PositionGetDouble(POSITION_PROFIT);
      datetime ot  = (datetime)PositionGetInteger(POSITION_TIME);

      int idx = FindExcursionIndex(ticket);
      if(idx < 0)
      {
         idx = ArraySize(g_excursions);
         ArrayResize(g_excursions, idx + 1);
         g_excursions[idx].ticket      = ticket;
         g_excursions[idx].symbol      = sym;
         g_excursions[idx].magic       = magic;
         g_excursions[idx].dir         = dir;
         g_excursions[idx].openPrice   = openP;
         g_excursions[idx].initialSL   = sl;
         double unit = Bridge_PipSize(sym);
         double fallbackDist = (openP >= 500.0) ? (openP * 0.0025) : (unit * 20.0);
         double rd = (sl > 0.0) ? MathAbs(openP - sl) : fallbackDist;
         g_excursions[idx].riskDist    = (rd > 0.0) ? rd : 0.001;
         g_excursions[idx].maxFavPrice = curP;
         g_excursions[idx].maxAdvPrice = curP;
         g_excursions[idx].mfeR        = 0.0;
         g_excursions[idx].maeR        = 0.0;
         g_excursions[idx].mfeUsd      = MathMax(0.0, prof);
         g_excursions[idx].maeUsd      = MathMin(0.0, prof);
         g_excursions[idx].openTime    = ot;
         g_excursions[idx].closedSince = 0;
         g_excursions[idx].mfeTime     = ot;
         g_excursions[idx].maeTime     = ot;
         g_excursions[idx].partialCount       = 0;
         g_excursions[idx].partialRealizedPnl = 0.0;
         double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
         double bid = SymbolInfoDouble(sym, SYMBOL_BID);
         g_excursions[idx].entrySpreadPips = (unit > 0.0 && ask > 0.0 && bid > 0.0) ? ((ask - bid) / unit) : 0.0;
         g_excursions[idx].initialVol      = vol;
         changed = true;
      }
      else
      {
         g_excursions[idx].closedSince = 0;
      }

      // If SL was initially 0 and user later set SL, capture initial riskDist
      if(g_excursions[idx].initialSL <= 0.0 && sl > 0.0)
      {
         g_excursions[idx].initialSL = sl;
         double rd = MathAbs(openP - sl);
         if(rd > 0.0) g_excursions[idx].riskDist = rd;
         changed = true;
      }

      double favMove = (dir > 0) ? (curP - openP) : (openP - curP);
      double advMove = -favMove;
      double rNowFav = (g_excursions[idx].riskDist > 0.0) ? (favMove / g_excursions[idx].riskDist) : 0.0;
      double rNowAdv = (g_excursions[idx].riskDist > 0.0) ? (advMove / g_excursions[idx].riskDist) : 0.0;

      if(rNowFav > g_excursions[idx].mfeR)
      {
         g_excursions[idx].mfeR        = rNowFav;
         g_excursions[idx].maxFavPrice = curP;
         g_excursions[idx].mfeTime     = nowSrv;
         changed = true;
      }
      if(rNowAdv > g_excursions[idx].maeR)
      {
         g_excursions[idx].maeR        = rNowAdv;
         g_excursions[idx].maxAdvPrice = curP;
         g_excursions[idx].maeTime     = nowSrv;
         changed = true;
      }
      if(prof > g_excursions[idx].mfeUsd) { g_excursions[idx].mfeUsd = prof; changed = true; }
      if(prof < g_excursions[idx].maeUsd) { g_excursions[idx].maeUsd = prof; changed = true; }
   }

   // Prune stale excursions after 120s grace so OnTradeTransaction and ExportHistorySnapshot both capture final MFE/MAE
   datetime nowUtc = TimeGMT();
   for(int i = ArraySize(g_excursions) - 1; i >= 0; i--)
   {
      if(!PositionSelectByTicket(g_excursions[i].ticket))
      {
         if(g_excursions[i].closedSince == 0)
            g_excursions[i].closedSince = nowUtc;
         else if((nowUtc - g_excursions[i].closedSince) >= 120)
         {
            int last = ArraySize(g_excursions) - 1;
            if(i != last) g_excursions[i] = g_excursions[last];
            ArrayResize(g_excursions, last);
            changed = true;
         }
      }
   }

   if(changed) SaveExcursionsToDisk();
}

//+------------------------------------------------------------------+
//| Export Live State Snapshot -> trading_bridge\state.json          |
//+------------------------------------------------------------------+
void WriteStateSnapshot()
{
   int fh = FileOpen(BRIDGE_STATE_TMP, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   datetime nowUtc = TimeGMT();
   datetime nowSrv = TimeCurrent();
   bool isReal     = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL);
   bool algoOn     = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);

   FileWriteString(fh, "{\n");
   FileWriteString(fh, StringFormat(
      "  \"ts_utc\": \"%s\", \"ts_epoch\": %I64d, \"ts_server\": \"%s\", \"bridge_version\": \"1.10\",\n",
      BotBridge_IsoTime(nowUtc), (long)nowUtc, BotBridge_IsoLocal(nowSrv)));

   FileWriteString(fh, StringFormat(
      "  \"account\": {\"login\": %I64d, \"broker\": \"%s\", \"server\": \"%s\", \"trade_mode\": \"%s\", "
      "\"currency\": \"%s\", \"balance\": %.2f, \"equity\": %.2f, \"profit\": %.2f, \"margin\": %.2f, "
      "\"margin_free\": %.2f, \"margin_level\": %.2f, \"leverage\": %I64d, \"algo_trading\": %s, "
      "\"allow_live_manual\": %s, \"max_manual_lots\": %.2f, \"max_manual_risk_pct\": %.2f},\n",
      AccountInfoInteger(ACCOUNT_LOGIN),
      BotBridge_JsonEscape(AccountInfoString(ACCOUNT_COMPANY)),
      BotBridge_JsonEscape(AccountInfoString(ACCOUNT_SERVER)),
      isReal ? "REAL" : "DEMO",
      BotBridge_JsonEscape(AccountInfoString(ACCOUNT_CURRENCY)),
      AccountInfoDouble(ACCOUNT_BALANCE),
      AccountInfoDouble(ACCOUNT_EQUITY),
      AccountInfoDouble(ACCOUNT_PROFIT),
      AccountInfoDouble(ACCOUNT_MARGIN),
      AccountInfoDouble(ACCOUNT_MARGIN_FREE),
      AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),
      AccountInfoInteger(ACCOUNT_LEVERAGE),
      algoOn ? "true" : "false",
      InpAllowLiveTrading ? "true" : "false",
      InpMaxManualLots,
      InpMaxManualRiskPct));

   // Controls map
   bool gPaused = (GlobalVariableCheck(BRIDGE_GV_PAUSE_ALL) && GlobalVariableGet(BRIDGE_GV_PAUSE_ALL) > 0.5);
   FileWriteString(fh, StringFormat("  \"controls\": {\"global_paused\": %s, \"paused_magics\": {", gPaused ? "true" : "false"));
   for(int i = 0; i < ArraySize(KNOWN_MAGICS); i++)
   {
      ulong m = KNOWN_MAGICS[i];
      string gv = BRIDGE_GV_PREFIX + IntegerToString((long)m);
      bool p = (GlobalVariableCheck(gv) && GlobalVariableGet(gv) > 0.5);
      FileWriteString(fh, StringFormat("%s\"%I64u\": %s", (i > 0 ? ", " : ""), m, p ? "true" : "false"));
   }
   FileWriteString(fh, "}},\n");

   // Open Positions
   FileWriteString(fh, "  \"positions\": [\n");
   int posTotal = PositionsTotal();
   bool firstPos = true;
   for(int i = 0; i < posTotal; i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !PositionSelectByTicket(tk)) continue;

      string sym   = PositionGetString(POSITION_SYMBOL);
      int digits   = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      ulong magic  = (ulong)PositionGetInteger(POSITION_MAGIC);
      bool isBuy   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double openP = PositionGetDouble(POSITION_PRICE_OPEN);
      double curP  = PositionGetDouble(POSITION_PRICE_CURRENT);
      double sl    = PositionGetDouble(POSITION_SL);
      double tp    = PositionGetDouble(POSITION_TP);
      double vol   = PositionGetDouble(POSITION_VOLUME);
      double prof  = PositionGetDouble(POSITION_PROFIT);
      double swap  = PositionGetDouble(POSITION_SWAP);
      datetime ot  = (datetime)PositionGetInteger(POSITION_TIME);
      string cmt   = PositionGetString(POSITION_COMMENT);

      double mfeR = 0.0, maeR = 0.0, curR = 0.0;
      int eIdx = FindExcursionIndex(tk);
      if(eIdx >= 0)
      {
         mfeR = g_excursions[eIdx].mfeR;
         maeR = g_excursions[eIdx].maeR;
         if(g_excursions[eIdx].riskDist > 0.0)
            curR = (isBuy ? (curP - openP) : (openP - curP)) / g_excursions[eIdx].riskDist;
      }

      FileWriteString(fh, StringFormat(
         "%s    {\"ticket\": %I64u, \"magic\": %I64u, \"strategy\": \"%s\", \"symbol\": \"%s\", "
         "\"side\": \"%s\", \"volume\": %.2f, \"open_price\": %.*f, \"current_price\": %.*f, "
         "\"sl\": %.*f, \"tp\": %.*f, \"profit\": %.2f, \"swap\": %.2f, \"open_time\": \"%s\", "
         "\"open_epoch\": %I64d, \"comment\": \"%s\", \"current_r\": %.2f, \"mfe_r\": %.2f, \"mae_r\": %.2f}",
         firstPos ? "" : ",\n",
         tk, magic, BotBridge_JsonEscape(BotBridge_StrategyNameByMagic(magic)),
         BotBridge_JsonEscape(sym), isBuy ? "BUY" : "SELL",
         vol, digits, openP, digits, curP, digits, sl, digits, tp,
         prof, swap, BotBridge_IsoTime(ot), (long)ot, BotBridge_JsonEscape(cmt),
         curR, mfeR, maeR));
      firstPos = false;
   }
   FileWriteString(fh, "\n  ],\n");

   // Pending Orders
   FileWriteString(fh, "  \"orders\": [\n");
   int ordTotal = OrdersTotal();
   bool firstOrd = true;
   for(int i = 0; i < ordTotal; i++)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      string sym  = OrderGetString(ORDER_SYMBOL);
      int digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      ulong magic = (ulong)OrderGetInteger(ORDER_MAGIC);
      ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      double price = OrderGetDouble(ORDER_PRICE_OPEN);
      double sl    = OrderGetDouble(ORDER_SL);
      double tp    = OrderGetDouble(ORDER_TP);
      double vol   = OrderGetDouble(ORDER_VOLUME_CURRENT);
      datetime st  = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      string cmt   = OrderGetString(ORDER_COMMENT);

      FileWriteString(fh, StringFormat(
         "%s    {\"ticket\": %I64u, \"magic\": %I64u, \"strategy\": \"%s\", \"symbol\": \"%s\", "
         "\"type\": \"%s\", \"volume\": %.2f, \"price\": %.*f, \"sl\": %.*f, \"tp\": %.*f, "
         "\"setup_time\": \"%s\", \"comment\": \"%s\"}",
         firstOrd ? "" : ",\n",
         tk, magic, BotBridge_JsonEscape(BotBridge_StrategyNameByMagic(magic)),
         BotBridge_JsonEscape(sym), EnumToString(otype), vol,
         digits, price, digits, sl, digits, tp, BotBridge_IsoTime(st), BotBridge_JsonEscape(cmt)));
      firstOrd = false;
   }
   FileWriteString(fh, "\n  ],\n");

   // Live Quotes Watchlist
   FileWriteString(fh, "  \"quotes\": [\n");
   bool firstQ = true;
   for(int i = 0; i < ArraySize(g_watchSymbols); i++)
   {
      string sym = g_watchSymbols[i];
      MqlTick tk;
      if(!SymbolInfoTick(sym, tk)) continue;
      int digits   = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double pt    = SymbolInfoDouble(sym, SYMBOL_POINT);
      double pip   = Bridge_PipSize(sym);
      double spPip = (pip > 0.0) ? ((tk.ask - tk.bid) / pip) : 0.0;

      FileWriteString(fh, StringFormat(
         "%s    {\"symbol\": \"%s\", \"bid\": %.*f, \"ask\": %.*f, \"spread_pips\": %.2f, "
         "\"digits\": %d, \"point\": %.8f, \"pip_size\": %.8f, \"vol_min\": %.2f, \"vol_max\": %.2f, \"vol_step\": %.2f}",
         firstQ ? "" : ",\n",
         BotBridge_JsonEscape(sym), digits, tk.bid, digits, tk.ask, spPip,
         digits, pt, pip,
         SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN),
         SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX),
         SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP)));
      firstQ = false;
   }
   FileWriteString(fh, "\n  ]\n}\n");
   FileClose(fh);

   FileMove(BRIDGE_STATE_TMP, FILE_COMMON, BRIDGE_STATE_FILE, FILE_COMMON | FILE_REWRITE);
   g_lastStateWrite = nowUtc;
}

//+------------------------------------------------------------------+
//| Export Closed Deal History -> trading_bridge\history.json        |
//+------------------------------------------------------------------+
struct SClosedTradeRec
{
   ulong    posId;
   ulong    magic;
   string   symbol;
   string   side;
   double   volume;
   double   outVolume;
   double   weightedExitSum;
   double   entryPrice;
   double   exitPrice;
   double   sl;
   double   tp;
   datetime entryTime;
   datetime exitTime;
   double   grossProfit;
   double   commission;
   double   swap;
   double   fee;
   string   entryComment;
   string   exitReason;
   int      outDealCount;
   bool     hasIn;
   bool     hasOut;
};

int FindClosedRec(SClosedTradeRec &arr[], const ulong posId)
{
   for(int i = 0; i < ArraySize(arr); i++)
      if(arr[i].posId == posId) return(i);
   return(-1);
}

string DecodeDealReason(const ENUM_DEAL_REASON r)
{
   switch(r)
   {
      case DEAL_REASON_SL:     return("SL");
      case DEAL_REASON_TP:     return("TP");
      case DEAL_REASON_SO:     return("STOP_OUT");
      case DEAL_REASON_EXPERT: return("EA");
      case DEAL_REASON_CLIENT: return("MANUAL_MT5");
      case DEAL_REASON_MOBILE: return("MOBILE");
      case DEAL_REASON_WEB:    return("WEB");
      default:                 return("OTHER");
   }
}

void ExportHistorySnapshot(const bool force = false)
{
   datetime nowSrv = TimeCurrent();
   datetime fromT  = nowSrv - (datetime)(InpHistoryDays * 86400);
   if(!HistorySelect(fromT, nowSrv + 86400)) return;

   int dealsTotal = HistoryDealsTotal();
   if(!force && dealsTotal == g_lastDealsCount && (TimeGMT() - g_lastHistorySync) < 300)
      return;

   g_lastDealsCount  = dealsTotal;
   g_lastHistorySync = TimeGMT();

   SClosedTradeRec recs[];
   ArrayResize(recs, 0);

   for(int i = 0; i < dealsTotal; i++)
   {
      ulong dealTk = HistoryDealGetTicket(i);
      if(dealTk == 0) continue;

      ENUM_DEAL_TYPE dtype = (ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTk, DEAL_TYPE);
      if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

      ulong posId = (ulong)HistoryDealGetInteger(dealTk, DEAL_POSITION_ID);
      if(posId == 0) continue;

      ENUM_DEAL_ENTRY entryType = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTk, DEAL_ENTRY);
      int idx = FindClosedRec(recs, posId);
      if(idx < 0)
      {
         idx = ArraySize(recs);
         ArrayResize(recs, idx + 1);
         recs[idx].posId           = posId;
         recs[idx].magic           = (ulong)HistoryDealGetInteger(dealTk, DEAL_MAGIC);
         recs[idx].symbol          = HistoryDealGetString(dealTk, DEAL_SYMBOL);
         recs[idx].side            = "";
         recs[idx].volume          = 0.0;
         recs[idx].outVolume       = 0.0;
         recs[idx].weightedExitSum = 0.0;
         recs[idx].entryPrice      = 0.0;
         recs[idx].exitPrice       = 0.0;
         recs[idx].sl              = 0.0;
         recs[idx].tp              = 0.0;
         recs[idx].entryTime       = 0;
         recs[idx].exitTime        = 0;
         recs[idx].grossProfit     = 0.0;
         recs[idx].commission      = 0.0;
         recs[idx].swap            = 0.0;
         recs[idx].fee             = 0.0;
         recs[idx].entryComment    = "";
         recs[idx].exitReason      = "";
         recs[idx].outDealCount    = 0;
         recs[idx].hasIn           = false;
         recs[idx].hasOut          = false;
      }

      double dVol   = HistoryDealGetDouble(dealTk, DEAL_VOLUME);
      double dPrice = HistoryDealGetDouble(dealTk, DEAL_PRICE);
      double dProf  = HistoryDealGetDouble(dealTk, DEAL_PROFIT);
      double dComm  = HistoryDealGetDouble(dealTk, DEAL_COMMISSION);
      double dSwap  = HistoryDealGetDouble(dealTk, DEAL_SWAP);
      double dFee   = HistoryDealGetDouble(dealTk, DEAL_FEE);
      double dSL    = HistoryDealGetDouble(dealTk, DEAL_SL);
      double dTP    = HistoryDealGetDouble(dealTk, DEAL_TP);
      datetime dT   = (datetime)HistoryDealGetInteger(dealTk, DEAL_TIME);
      string dCmt   = HistoryDealGetString(dealTk, DEAL_COMMENT);
      ulong  dMagic = (ulong)HistoryDealGetInteger(dealTk, DEAL_MAGIC);

      recs[idx].commission += dComm;
      recs[idx].swap       += dSwap;
      recs[idx].fee        += dFee;
      if(recs[idx].magic == 0 && dMagic != 0) recs[idx].magic = dMagic;

      if(entryType == DEAL_ENTRY_IN)
      {
         recs[idx].hasIn      = true;
         recs[idx].side       = (dtype == DEAL_TYPE_BUY) ? "BUY" : "SELL";
         recs[idx].volume    += dVol;
         recs[idx].entryPrice = dPrice;
         recs[idx].entryTime  = dT;
         if(dSL > 0.0) recs[idx].sl = dSL;
         if(dTP > 0.0) recs[idx].tp = dTP;
         if(StringLen(dCmt) > 0) recs[idx].entryComment = dCmt;
      }
      else if(entryType == DEAL_ENTRY_OUT || entryType == DEAL_ENTRY_OUT_BY || entryType == DEAL_ENTRY_INOUT)
      {
         recs[idx].hasOut           = true;
         recs[idx].outDealCount++;
         recs[idx].outVolume       += dVol;
         recs[idx].weightedExitSum += (dPrice * dVol);
         recs[idx].exitPrice        = (recs[idx].outVolume > 0.0) ? (recs[idx].weightedExitSum / recs[idx].outVolume) : dPrice;
         recs[idx].exitTime         = dT;
         recs[idx].grossProfit     += dProf;
         if(dSL > 0.0 && recs[idx].sl <= 0.0) recs[idx].sl = dSL;
         if(dTP > 0.0 && recs[idx].tp <= 0.0) recs[idx].tp = dTP;
         recs[idx].exitReason       = DecodeDealReason((ENUM_DEAL_REASON)HistoryDealGetInteger(dealTk, DEAL_REASON));
      }
   }

   int fh = FileOpen(BRIDGE_HISTORY_TMP, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   FileWriteString(fh, StringFormat("{\"ts_utc\":\"%s\",\"account\":%I64d,\"trades\":[\n",
                                    BotBridge_IsoTime(TimeGMT()), AccountInfoInteger(ACCOUNT_LOGIN)));
   bool first = true;
   for(int i = 0; i < ArraySize(recs); i++)
   {
      if(!recs[i].hasIn || !recs[i].hasOut) continue;
      // Do not export partially-closed positions as closed while still open
      if(PositionSelectByTicket(recs[i].posId)) continue;

      int digits   = (int)SymbolInfoInteger(recs[i].symbol, SYMBOL_DIGITS);
      double netP  = recs[i].grossProfit + recs[i].commission + recs[i].swap + recs[i].fee;
      long durSec  = (long)(recs[i].exitTime - recs[i].entryTime);

      double initSL   = recs[i].sl;
      double riskDist = (initSL > 0.0 && recs[i].entryPrice > 0.0) ? MathAbs(recs[i].entryPrice - initSL) : 0.0;
      bool   hasExc   = false;
      double mfeR = 0.0, maeR = 0.0, mfeUsd = 0.0, maeUsd = 0.0;
      int    eIdx = FindExcursionIndex(recs[i].posId);
      if(eIdx >= 0)
      {
         hasExc = true;
         mfeR   = g_excursions[eIdx].mfeR;
         maeR   = g_excursions[eIdx].maeR;
         mfeUsd = g_excursions[eIdx].mfeUsd;
         maeUsd = g_excursions[eIdx].maeUsd;
         if(g_excursions[eIdx].initialSL > 0.0)
         {
            initSL   = g_excursions[eIdx].initialSL;
            riskDist = g_excursions[eIdx].riskDist;
         }
      }

      double realR = 0.0;
      if(riskDist > 0.0 && recs[i].entryPrice > 0.0)
      {
         double mv = (recs[i].side == "BUY") ? (recs[i].exitPrice - recs[i].entryPrice)
                                             : (recs[i].entryPrice - recs[i].exitPrice);
         realR = mv / riskDist;
      }

      string excJson = hasExc
         ? StringFormat(",\"mfe_r\":%.2f,\"mae_r\":%.2f,\"mfe_usd\":%.2f,\"mae_usd\":%.2f", mfeR, maeR, mfeUsd, maeUsd)
         : "";
      string exReason = (recs[i].outDealCount > 1 && StringFind(recs[i].exitReason, "PARTIAL") < 0)
                        ? ("PARTIAL+" + recs[i].exitReason) : recs[i].exitReason;

      FileWriteString(fh, StringFormat(
         "%s  {\"position_id\":%I64u,\"magic\":%I64u,\"strategy\":\"%s\",\"symbol\":\"%s\",\"side\":\"%s\","
         "\"volume\":%.2f,\"entry_price\":%.*f,\"exit_price\":%.*f,\"sl\":%.*f,\"initial_sl\":%.*f,\"tp\":%.*f,"
         "\"entry_time\":\"%s\",\"exit_time\":\"%s\",\"entry_epoch\":%I64d,\"exit_epoch\":%I64d,"
         "\"duration_sec\":%I64d,\"gross_profit\":%.2f,\"commission\":%.2f,\"swap\":%.2f,\"fee\":%.2f,\"net_profit\":%.2f,"
         "\"realized_r\":%.2f,\"partial_exits\":%d,\"exit_reason\":\"%s\",\"comment\":\"%s\"%s}",
         first ? "" : ",\n",
         recs[i].posId, recs[i].magic,
         BotBridge_JsonEscape(BotBridge_StrategyNameByMagic(recs[i].magic)),
         BotBridge_JsonEscape(recs[i].symbol), recs[i].side,
         recs[i].volume,
         digits, recs[i].entryPrice, digits, recs[i].exitPrice, digits, recs[i].sl, digits, initSL, digits, recs[i].tp,
         BotBridge_IsoTime(recs[i].entryTime), BotBridge_IsoTime(recs[i].exitTime),
         (long)recs[i].entryTime, (long)recs[i].exitTime, durSec,
         recs[i].grossProfit, recs[i].commission, recs[i].swap, recs[i].fee, netP,
         realR, MathMax(0, recs[i].outDealCount - 1), exReason, BotBridge_JsonEscape(recs[i].entryComment), excJson));
      first = false;
   }
   FileWriteString(fh, "\n]}\n");
   FileClose(fh);
   FileMove(BRIDGE_HISTORY_TMP, FILE_COMMON, BRIDGE_HISTORY_FILE, FILE_COMMON | FILE_REWRITE);
}

//+------------------------------------------------------------------+
//| Command Ack Helper -> trading_bridge\acks\ack_<id>.json          |
//+------------------------------------------------------------------+
void WriteCommandAck(const string cmdId, const bool ok, const string action,
                     const string message, const ulong ticket = 0,
                     const double fillPrice = 0.0, const uint retcode = 0)
{
   string base = BRIDGE_ACKS_DIR + "\\ack_" + BotBridge_CleanToken(cmdId);
   string tmp  = base + ".tmp";
   string dst  = base + ".json";

   int fh = FileOpen(tmp, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   FileWriteString(fh, StringFormat(
      "{\"cmd_id\":\"%s\",\"ok\":%s,\"action\":\"%s\",\"message\":\"%s\","
      "\"ticket\":%I64u,\"fill_price\":%.6f,\"retcode\":%u,\"ts_utc\":\"%s\"}\n",
      BotBridge_JsonEscape(cmdId), ok ? "true" : "false",
      BotBridge_JsonEscape(action), BotBridge_JsonEscape(message),
      ticket, fillPrice, retcode, BotBridge_IsoTime(TimeGMT())));
   FileClose(fh);
   FileMove(tmp, FILE_COMMON, dst, FILE_COMMON | FILE_REWRITE);
}

//+------------------------------------------------------------------+
//| Key-value lookup helper for parsed command files                 |
//+------------------------------------------------------------------+
string GetKV(const string &keys[], const string &vals[], const string key, const string defVal = "")
{
   for(int i = 0; i < ArraySize(keys); i++)
      if(keys[i] == key) return(vals[i]);
   return(defVal);
}

//+------------------------------------------------------------------+
//| Execute one Dashboard command file                               |
//+------------------------------------------------------------------+
void ExecuteCommandFile(const string fileName)
{
   string relPath = BRIDGE_COMMANDS_DIR + "\\" + fileName;
   int fh = FileOpen(relPath, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   string keys[], vals[];
   ArrayResize(keys, 0);
   ArrayResize(vals, 0);

   while(!FileIsEnding(fh))
   {
      string line = FileReadString(fh);
      StringReplace(line, "\r", "");
      int eq = StringFind(line, "=");
      if(eq <= 0) continue;
      int n = ArraySize(keys);
      ArrayResize(keys, n + 1);
      ArrayResize(vals, n + 1);
      keys[n] = StringSubstr(line, 0, eq);
      vals[n] = StringSubstr(line, eq + 1);
   }
   FileClose(fh);
   FileDelete(relPath, FILE_COMMON);

   string cmdId  = GetKV(keys, vals, "cmd_id", fileName);
   string action = GetKV(keys, vals, "action", "");
   if(StringLen(action) == 0)
   {
      WriteCommandAck(cmdId, false, "UNKNOWN", "Empty command action");
      return;
   }

   g_cmdsProcessed++;
   g_lastCmdSummary = action + " (" + TimeToString(TimeCurrent(), TIME_SECONDS) + ")";

   bool isReal = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL);

   //--- 1. PAUSE / RESUME CONTROLS
   if(action == "PAUSE_EA" || action == "RESUME_EA")
   {
      ulong m = (ulong)StringToInteger(GetKV(keys, vals, "magic", "0"));
      bool pauseFlag = (action == "PAUSE_EA");
      BotBridge_SetPaused(m, pauseFlag);
      SaveControlStateToDisk();
      BotBridge_LogEvent(pauseFlag ? "EA_PAUSED" : "EA_RESUMED", m,
                         BotBridge_StrategyNameByMagic(m), _Symbol, _Period, "NONE",
                         pauseFlag ? "Paused from Dashboard" : "Resumed from Dashboard");
      WriteCommandAck(cmdId, true, action,
                      StringFormat("%s %s", pauseFlag ? "Paused" : "Resumed", BotBridge_StrategyNameByMagic(m)));
      WriteStateSnapshot();
      return;
   }
   if(action == "PAUSE_ALL" || action == "RESUME_ALL")
   {
      bool pauseFlag = (action == "PAUSE_ALL");
      BotBridge_SetPaused(0, pauseFlag);
      SaveControlStateToDisk();
      BotBridge_LogEvent(pauseFlag ? "GLOBAL_PAUSED" : "GLOBAL_RESUMED", 0,
                         "ALL_EAS", _Symbol, _Period, "NONE",
                         pauseFlag ? "All EAs paused from Dashboard" : "All EAs resumed from Dashboard");
      WriteCommandAck(cmdId, true, action, pauseFlag ? "All EAs paused globally" : "Global pause cleared");
      WriteStateSnapshot();
      return;
   }

   //--- 2. TRADE EXECUTION SAFETY LOCK ON REAL ACCOUNTS
   if(isReal && !InpAllowLiveTrading)
   {
      string msg = "Blocked: REAL account trading disabled (InpAllowLiveTrading=false in Dashboard_Bridge_EA)";
      BotBridge_LogEvent("CMD_BLOCKED", InpMagicNumber, "Dashboard_Bridge_EA", _Symbol, _Period, "NONE", msg);
      WriteCommandAck(cmdId, false, action, msg);
      return;
   }

   //--- 3. PLACE MANUAL TRADE
   if(action == "PLACE_TRADE")
   {
      string sym       = GetKV(keys, vals, "symbol", _Symbol);
      string side      = GetKV(keys, vals, "side", "BUY");
      string orderType = GetKV(keys, vals, "order_type", "MARKET");
      string lotMode   = GetKV(keys, vals, "lot_mode", "FIXED");
      double reqLots   = StringToDouble(GetKV(keys, vals, "lots", "0.01"));
      double riskPct   = StringToDouble(GetKV(keys, vals, "risk_pct", "0.5"));
      double reqPrice  = StringToDouble(GetKV(keys, vals, "entry_price", "0"));
      double slPrice   = StringToDouble(GetKV(keys, vals, "sl_price", "0"));
      double slPips    = StringToDouble(GetKV(keys, vals, "sl_pips", "0"));
      double tpPrice   = StringToDouble(GetKV(keys, vals, "tp_price", "0"));
      double tpRR      = StringToDouble(GetKV(keys, vals, "tp_rr", "0"));
      string cmt       = GetKV(keys, vals, "comment", InpDefaultComment);

      if(!SymbolSelect(sym, true))
      {
         WriteCommandAck(cmdId, false, action, "Symbol not found: " + sym);
         return;
      }

      int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double pip    = Bridge_PipSize(sym);
      double ask    = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid    = SymbolInfoDouble(sym, SYMBOL_BID);
      bool   isBuy  = (side == "BUY");
      double refP   = (orderType == "MARKET") ? (isBuy ? ask : bid) : NormalizeDouble(reqPrice, digits);

      if(refP <= 0.0)
      {
         WriteCommandAck(cmdId, false, action, "Invalid quote/entry price for " + sym);
         return;
      }

      if(slPrice <= 0.0 && slPips > 0.0)
         slPrice = isBuy ? (refP - slPips * pip) : (refP + slPips * pip);
      slPrice = (slPrice > 0.0) ? NormalizeDouble(slPrice, digits) : 0.0;

      if(tpPrice <= 0.0 && tpRR > 0.0 && slPrice > 0.0)
      {
         double sd = MathAbs(refP - slPrice);
         tpPrice = isBuy ? (refP + sd * tpRR) : (refP - sd * tpRR);
      }
      tpPrice = (tpPrice > 0.0) ? NormalizeDouble(tpPrice, digits) : 0.0;

      double lots = 0.0;
      if(lotMode == "RISK_PCT")
      {
         if(slPrice <= 0.0)
         {
            WriteCommandAck(cmdId, false, action, "Risk-% sizing requires a valid Stop Loss");
            return;
         }
         lots = Bridge_CalcRiskLots(sym, riskPct, MathAbs(refP - slPrice));
      }
      else
      {
         lots = Bridge_NormalizeLots(sym, reqLots);
      }

      if(lots <= 0.0)
      {
         WriteCommandAck(cmdId, false, action, "Calculated lot size is invalid");
         return;
      }

      g_trade.SetExpertMagicNumber(InpMagicNumber);
      g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
      g_trade.SetTypeFillingBySymbol(sym);

      bool ok = false;
      if(orderType == "MARKET")
         ok = isBuy ? g_trade.Buy(lots, sym, ask, slPrice, tpPrice, cmt)
                    : g_trade.Sell(lots, sym, bid, slPrice, tpPrice, cmt);
      else if(orderType == "BUY_LIMIT")
         ok = g_trade.BuyLimit(lots, refP, sym, slPrice, tpPrice, ORDER_TIME_GTC, 0, cmt);
      else if(orderType == "SELL_LIMIT")
         ok = g_trade.SellLimit(lots, refP, sym, slPrice, tpPrice, ORDER_TIME_GTC, 0, cmt);
      else if(orderType == "BUY_STOP")
         ok = g_trade.BuyStop(lots, refP, sym, slPrice, tpPrice, ORDER_TIME_GTC, 0, cmt);
      else if(orderType == "SELL_STOP")
         ok = g_trade.SellStop(lots, refP, sym, slPrice, tpPrice, ORDER_TIME_GTC, 0, cmt);

      uint   rc    = g_trade.ResultRetcode();
      ulong  tk    = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : refP;
      double spPip = (pip > 0.0) ? ((ask - bid) / pip) : 0.0;

      if(ok)
      {
         string mFeat = StringFormat("{\"source\":\"dashboard_manual\",\"order_type\":\"%s\",\"lot_mode\":\"%s\",\"risk_pct\":%.2f,\"sl_pips\":%.2f,\"tp_rr\":%.2f}",
                                     BotBridge_JsonEscape(orderType), BotBridge_JsonEscape(lotMode), riskPct, slPips, tpRR);
         BotBridge_LogTradeOpen(InpMagicNumber, "Dashboard_Manual", sym, _Period, tk,
                                (orderType == "MARKET" ? side : orderType),
                                lots, refP, fillP, slPrice, tpPrice, spPip, 0.0, cmt, mFeat, pip);
         WriteCommandAck(cmdId, true, action,
                         StringFormat("%s %.2f %s @ %.*f (%s)", orderType, lots, sym, digits, fillP, g_trade.ResultRetcodeDescription()),
                         tk, fillP, rc);
      }
      else
      {
         string errMsg = StringFormat("Order rejected: %s (ret=%u)", g_trade.ResultRetcodeDescription(), rc);
         BotBridge_LogOrderError(InpMagicNumber, "Dashboard_Manual", sym, _Period, side,
                                 rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                                 refP, lots, slPrice, tpPrice, cmt);
         WriteCommandAck(cmdId, false, action, errMsg, tk, fillP, rc);
      }
      UpdateExcursions();
      WriteStateSnapshot();
      return;
   }

   //--- 4. CLOSE POSITION (Full or Partial %)
   if(action == "CLOSE_POSITION")
   {
      ulong  tk  = (ulong)StringToInteger(GetKV(keys, vals, "ticket", "0"));
      double pct = StringToDouble(GetKV(keys, vals, "close_pct", "100"));
      if(!PositionSelectByTicket(tk))
      {
         WriteCommandAck(cmdId, false, action, "Position not found: " + IntegerToString((long)tk));
         return;
      }
      string sym = PositionGetString(POSITION_SYMBOL);
      ulong  posMagic = (ulong)PositionGetInteger(POSITION_MAGIC);
      bool   posBuy   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double vol = PositionGetDouble(POSITION_VOLUME);
      g_trade.SetTypeFillingBySymbol(sym);

      bool ok = false;
      double closedVol = vol;
      if(pct > 0.0 && pct < 99.5)
      {
         double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
         double minV = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
         if(step <= 0.0) step = 0.01;
         double closeVol = MathFloor((vol * (pct / 100.0)) / step + 1e-9) * step;
         if(closeVol >= minV && (vol - closeVol) >= minV)
         {
            closedVol = NormalizeDouble(closeVol, 2);
            ok = g_trade.PositionClosePartial(tk, closedVol, InpMaxSlippagePoints);
         }
         else
            ok = g_trade.PositionClose(tk, InpMaxSlippagePoints);
      }
      else
      {
         ok = g_trade.PositionClose(tk, InpMaxSlippagePoints);
      }

      if(ok)
      {
         BotBridge_LogTradeManage("TRADE_CLOSED_MANUAL", posMagic, BotBridge_StrategyNameByMagic(posMagic),
                                  sym, _Period, tk, posBuy ? "BUY" : "SELL",
                                  StringFormat("Dashboard close %.0f%% (%.2f lots)", pct, closedVol),
                                  StringFormat("{\"ticket\":%I64u,\"close_pct\":%.1f,\"closed_vol\":%.2f,\"fill_price\":%.6f}",
                                               tk, pct, closedVol, g_trade.ResultPrice()));
      }
      else
      {
         BotBridge_LogOrderError(posMagic, BotBridge_StrategyNameByMagic(posMagic), sym, _Period,
                                 posBuy ? "BUY" : "SELL", g_trade.ResultRetcode(),
                                 g_trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, closedVol, 0.0, 0.0, "CLOSE_POSITION");
      }

      WriteCommandAck(cmdId, ok, action,
                      ok ? ("Closed position #" + IntegerToString((long)tk))
                         : ("Close failed: " + g_trade.ResultRetcodeDescription()),
                      tk, g_trade.ResultPrice(), g_trade.ResultRetcode());
      WriteStateSnapshot();
      ExportHistorySnapshot(true);
      return;
   }

   //--- 5. MODIFY SL/TP OR MOVE TO BREAK-EVEN
   if(action == "MODIFY_POSITION" || action == "MOVE_BE")
   {
      ulong tk = (ulong)StringToInteger(GetKV(keys, vals, "ticket", "0"));
      if(!PositionSelectByTicket(tk))
      {
         WriteCommandAck(cmdId, false, action, "Position not found");
         return;
      }
      string sym   = PositionGetString(POSITION_SYMBOL);
      int digits   = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      bool isBuy   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double openP = PositionGetDouble(POSITION_PRICE_OPEN);
      double newSL = PositionGetDouble(POSITION_SL);
      double newTP = PositionGetDouble(POSITION_TP);

      if(action == "MOVE_BE")
      {
         double lockPips = StringToDouble(GetKV(keys, vals, "lock_pips", "0.5"));
         double pip = Bridge_PipSize(sym);
         newSL = NormalizeDouble(isBuy ? (openP + lockPips * pip) : (openP - lockPips * pip), digits);
      }
      else
      {
         string sSL = GetKV(keys, vals, "sl", "");
         string sTP = GetKV(keys, vals, "tp", "");
         if(StringLen(sSL) > 0) newSL = NormalizeDouble(StringToDouble(sSL), digits);
         if(StringLen(sTP) > 0) newTP = NormalizeDouble(StringToDouble(sTP), digits);
      }

      double oldSL   = PositionGetDouble(POSITION_SL);
      ulong  posMg   = (ulong)PositionGetInteger(POSITION_MAGIC);
      bool ok = g_trade.PositionModify(tk, newSL, newTP);
      if(ok)
      {
         BotBridge_LogTradeManage(action == "MOVE_BE" ? "TRADE_BE_MANUAL" : "TRADE_MODIFIED",
                                  posMg, BotBridge_StrategyNameByMagic(posMg),
                                  sym, _Period, tk, isBuy ? "BUY" : "SELL",
                                  StringFormat("Ticket=%I64u SL=%.*f->%.*f TP=%.*f", tk, digits, oldSL, digits, newSL, digits, newTP),
                                  StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"tp\":%.*f,\"source\":\"dashboard_manual\"}",
                                               tk, digits, oldSL, digits, newSL, digits, newTP));
      }
      else
      {
         BotBridge_LogOrderError(posMg, BotBridge_StrategyNameByMagic(posMg), sym, _Period,
                                 isBuy ? "BUY" : "SELL", g_trade.ResultRetcode(),
                                 g_trade.ResultRetcodeDescription(), GetLastError(),
                                 openP, PositionGetDouble(POSITION_VOLUME), newSL, newTP, action);
      }
      WriteCommandAck(cmdId, ok, action,
                      ok ? "Position modified" : ("Modify failed: " + g_trade.ResultRetcodeDescription()),
                      tk, 0.0, g_trade.ResultRetcode());
      WriteStateSnapshot();
      return;
   }

   //--- 6. CANCEL PENDING ORDER
   if(action == "CANCEL_ORDER")
   {
      ulong tk = (ulong)StringToInteger(GetKV(keys, vals, "ticket", "0"));
      string ordSym = _Symbol;
      ulong  ordMagic = InpMagicNumber;
      if(OrderSelect(tk))
      {
         ordSym   = OrderGetString(ORDER_SYMBOL);
         ordMagic = (ulong)OrderGetInteger(ORDER_MAGIC);
      }
      bool ok  = g_trade.OrderDelete(tk);
      if(ok)
      {
         BotBridge_LogTradeManage("PENDING_CANCELED", ordMagic, BotBridge_StrategyNameByMagic(ordMagic),
                                  ordSym, _Period, tk, "NONE", "Canceled from Dashboard",
                                  StringFormat("{\"ticket\":%I64u,\"source\":\"dashboard_manual\"}", tk));
      }
      else
      {
         BotBridge_LogOrderError(ordMagic, BotBridge_StrategyNameByMagic(ordMagic), ordSym, _Period, "NONE",
                                 g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, 0.0, 0.0, 0.0, "CANCEL_ORDER");
      }
      WriteCommandAck(cmdId, ok, action,
                      ok ? ("Canceled order #" + IntegerToString((long)tk))
                         : ("Cancel failed: " + g_trade.ResultRetcodeDescription()),
                      tk, 0.0, g_trade.ResultRetcode());
      WriteStateSnapshot();
      return;
   }

   //--- 7. EMERGENCY FLATTEN ALL (or single magic)
   if(action == "FLATTEN_ALL" || action == "CANCEL_ALL_PENDING")
   {
      ulong filterMagic = (ulong)StringToInteger(GetKV(keys, vals, "magic", "0"));
      int closedPos = 0, canceledOrd = 0;

      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0 || !OrderSelect(tk)) continue;
         if(filterMagic > 0 && (ulong)OrderGetInteger(ORDER_MAGIC) != filterMagic) continue;
         if(g_trade.OrderDelete(tk)) canceledOrd++;
      }

      if(action == "FLATTEN_ALL")
      {
         for(int i = PositionsTotal() - 1; i >= 0; i--)
         {
            ulong tk = PositionGetTicket(i);
            if(tk == 0 || !PositionSelectByTicket(tk)) continue;
            if(filterMagic > 0 && (ulong)PositionGetInteger(POSITION_MAGIC) != filterMagic) continue;
            g_trade.SetTypeFillingBySymbol(PositionGetString(POSITION_SYMBOL));
            if(g_trade.PositionClose(tk, InpMaxSlippagePoints)) closedPos++;
         }
      }

      string summary = StringFormat("Closed %d position(s), canceled %d pending order(s)", closedPos, canceledOrd);
      BotBridge_LogEvent(action, filterMagic, "Dashboard_Bridge_EA", _Symbol, _Period, "NONE", summary);
      WriteCommandAck(cmdId, true, action, summary);
      WriteStateSnapshot();
      ExportHistorySnapshot(true);
      return;
   }

   WriteCommandAck(cmdId, false, action, "Unsupported command action: " + action);
}

//+------------------------------------------------------------------+
//| Poll trading_bridge\commands\cmd_*.txt                           |
//+------------------------------------------------------------------+
void PollCommands()
{
   string found = "";
   long searchH = FileFindFirst(BRIDGE_COMMANDS_DIR + "\\cmd_*.txt", found, FILE_COMMON);
   if(searchH == INVALID_HANDLE) return;

   string files[];
   ArrayResize(files, 0);
   do
   {
      if(StringFind(found, ".tmp") < 0)
      {
         int n = ArraySize(files);
         ArrayResize(files, n + 1);
         files[n] = found;
      }
   } while(FileFindNext(searchH, found));
   FileFindClose(searchH);

   for(int i = 0; i < ArraySize(files); i++)
      ExecuteCommandFile(files[i]);
}

//+------------------------------------------------------------------+
//| OnTradeTransaction: Log DEAL_FILLED & rich TRADE_CLOSED MFE/MAE  |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(!BotBridge_IsLiveRuntime()) return;
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0) return;

   if(!HistoryDealSelect(trans.deal)) return;
   ENUM_DEAL_TYPE  dtype     = (ENUM_DEAL_TYPE)HistoryDealGetInteger(trans.deal, DEAL_TYPE);
   if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) return;

   ENUM_DEAL_ENTRY entryType = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   ulong  posId  = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   ulong  ordTk  = (ulong)HistoryDealGetInteger(trans.deal, DEAL_ORDER);
   ulong  magic  = (ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   string sym    = HistoryDealGetString(trans.deal, DEAL_SYMBOL);
   double price  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double vol    = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   double comm   = HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   string cmt    = HistoryDealGetString(trans.deal, DEAL_COMMENT);
   string reason = DecodeDealReason((ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON));
   int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double unit   = Bridge_PipSize(sym);
   double ask    = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(sym, SYMBOL_BID);
   double spNow  = (unit > 0.0 && ask > 0.0 && bid > 0.0) ? ((ask - bid) / unit) : 0.0;

   //--- A. Authoritative Entry Fill (captures Market fills AND Pending Limit/Stop fills with real slippage!)
   if(entryType == DEAL_ENTRY_IN)
   {
      bool   isBuy  = (dtype == DEAL_TYPE_BUY);
      string sideIn = isBuy ? "BUY" : "SELL";
      double slNow = 0.0, tpNow = 0.0, ordPrice = 0.0;
      if(PositionSelectByTicket(posId))
      {
         slNow = PositionGetDouble(POSITION_SL);
         tpNow = PositionGetDouble(POSITION_TP);
      }
      if(ordTk > 0 && HistoryOrderSelect(ordTk))
      {
         ordPrice = HistoryOrderGetDouble(ordTk, ORDER_PRICE_OPEN);
         if(slNow <= 0.0) slNow = HistoryOrderGetDouble(ordTk, ORDER_SL);
         if(tpNow <= 0.0) tpNow = HistoryOrderGetDouble(ordTk, ORDER_TP);
      }
      double pt        = SymbolInfoDouble(sym, SYMBOL_POINT);
      double slipPrice = (ordPrice > 0.0) ? (isBuy ? (price - ordPrice) : (ordPrice - price)) : 0.0;
      double slipPts   = (pt > 0.0) ? (slipPrice / pt) : 0.0;
      double slipPips  = (unit > 0.0) ? (slipPrice / unit) : 0.0;

      string extraIn = StringFormat(
         "{\"position_id\":%I64u,\"deal\":%I64u,\"order\":%I64u,\"volume\":%.2f,"
         "\"order_price\":%.*f,\"fill_price\":%.*f,\"sl\":%.*f,\"tp\":%.*f,"
         "\"slippage_price\":%.*f,\"slippage_points\":%.1f,\"slippage_pips\":%.2f,"
         "\"commission\":%.2f,\"bid\":%.*f,\"ask\":%.*f,\"spread_pips\":%.2f,"
         "\"deal_reason\":\"%s\",\"comment\":\"%s\"}",
         posId, trans.deal, ordTk, vol,
         digits, ordPrice, digits, price, digits, slNow, digits, tpNow,
         digits, slipPrice, slipPts, slipPips,
         comm, digits, bid, digits, ask, spNow, reason, BotBridge_JsonEscape(cmt));

      BotBridge_LogEventEx("TRADE", "DEAL_FILLED", magic, BotBridge_StrategyNameByMagic(magic),
                           sym, _Period, sideIn,
                           StringFormat("Filled %.2f %s @ %.*f (Pos #%I64u | slip=%.2fp | %s)", vol, sym, digits, price, posId, slipPips, reason),
                           posId, extraIn);
      UpdateExcursions();
      WriteStateSnapshot();
      return;
   }

   //--- B. Partial or Final Position Exit
   if(entryType != DEAL_ENTRY_OUT && entryType != DEAL_ENTRY_OUT_BY && entryType != DEAL_ENTRY_INOUT)
      return;

   double gross  = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
   double swap   = HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   double fee    = HistoryDealGetDouble(trans.deal, DEAL_FEE);
   double netP   = gross + comm + swap + fee;
   bool   isPartial = PositionSelectByTicket(posId);

   double mfeR = 0.0, maeR = 0.0, mfeUsd = 0.0, maeUsd = 0.0, realizedR = 0.0;
   double openP = 0.0, initSL = 0.0, maxFavP = 0.0, maxAdvP = 0.0, entrySp = 0.0;
   long   durSec = 0, tMfeSec = 0, tMaeSec = 0;
   int    partialCnt = 0;
   string side   = (dtype == DEAL_TYPE_SELL) ? "BUY" : "SELL";

   int eIdx = FindExcursionIndex(posId);
   if(eIdx >= 0)
   {
      openP    = g_excursions[eIdx].openPrice;
      initSL   = g_excursions[eIdx].initialSL;
      mfeR     = g_excursions[eIdx].mfeR;
      maeR     = g_excursions[eIdx].maeR;
      mfeUsd   = g_excursions[eIdx].mfeUsd;
      maeUsd   = g_excursions[eIdx].maeUsd;
      maxFavP  = g_excursions[eIdx].maxFavPrice;
      maxAdvP  = g_excursions[eIdx].maxAdvPrice;
      entrySp  = g_excursions[eIdx].entrySpreadPips;
      side     = (g_excursions[eIdx].dir > 0) ? "BUY" : "SELL";
      durSec   = (long)(TimeCurrent() - g_excursions[eIdx].openTime);
      tMfeSec  = (g_excursions[eIdx].mfeTime >= g_excursions[eIdx].openTime)
                 ? (long)(g_excursions[eIdx].mfeTime - g_excursions[eIdx].openTime) : 0;
      tMaeSec  = (g_excursions[eIdx].maeTime >= g_excursions[eIdx].openTime)
                 ? (long)(g_excursions[eIdx].maeTime - g_excursions[eIdx].openTime) : 0;
      if(isPartial)
      {
         g_excursions[eIdx].partialCount++;
         g_excursions[eIdx].partialRealizedPnl += netP;
      }
      partialCnt = g_excursions[eIdx].partialCount;
      if(g_excursions[eIdx].riskDist > 0.0)
      {
         double mv = (g_excursions[eIdx].dir > 0) ? (price - openP) : (openP - price);
         realizedR = mv / g_excursions[eIdx].riskDist;
      }
   }

   double givebackR  = MathMax(0.0, mfeR - realizedR);
   double capturePct = (mfeR > 0.05) ? ((realizedR / mfeR) * 100.0) : 0.0;

   string extra = StringFormat(
      "{\"position_id\":%I64u,\"deal\":%I64u,\"volume\":%.2f,\"open_price\":%.*f,\"exit_price\":%.*f,"
      "\"initial_sl\":%.*f,\"gross_profit\":%.2f,\"commission\":%.2f,\"swap\":%.2f,\"fee\":%.2f,\"net_profit\":%.2f,"
      "\"realized_r\":%.2f,\"mfe_r\":%.2f,\"mae_r\":%.2f,\"mfe_usd\":%.2f,\"mae_usd\":%.2f,"
      "\"max_fav_price\":%.*f,\"max_adv_price\":%.*f,\"giveback_r\":%.2f,\"capture_pct\":%.1f,"
      "\"time_to_mfe_sec\":%I64d,\"time_to_mae_sec\":%I64d,\"duration_sec\":%I64d,"
      "\"entry_spread_pips\":%.2f,\"spread_at_exit\":%.2f,\"is_partial\":%s,\"partial_count\":%d,\"close_reason\":\"%s\"}",
      posId, trans.deal, vol, digits, openP, digits, price,
      digits, initSL, gross, comm, swap, fee, netP,
      realizedR, mfeR, maeR, mfeUsd, maeUsd,
      digits, maxFavP, digits, maxAdvP, givebackR, capturePct,
      tMfeSec, tMaeSec, durSec,
      entrySp, spNow, isPartial ? "true" : "false", partialCnt, reason);

   BotBridge_LogEventEx("TRADE", isPartial ? "TRADE_PARTIAL_CLOSED" : "TRADE_CLOSED",
                        magic, BotBridge_StrategyNameByMagic(magic),
                        sym, _Period, side,
                        StringFormat("%s%s Net=%.2f (%.2fR | MFE=+%.2fR MAE=-%.2fR | Giveback=%.2fR)",
                                     isPartial ? "PARTIAL " : "", reason, netP, realizedR, mfeR, maeR, givebackR),
                        posId, extra);

   ExportHistorySnapshot(true);
   WriteStateSnapshot();
}

//+------------------------------------------------------------------+
//| Chart HUD                                                        |
//+------------------------------------------------------------------+
void DrawHUD()
{
   if(!InpShowChartHUD || MQLInfoInteger(MQL_OPTIMIZATION)) return;
   bool gPaused = (GlobalVariableCheck(BRIDGE_GV_PAUSE_ALL) && GlobalVariableGet(BRIDGE_GV_PAUSE_ALL) > 0.5);
   string hud = StringFormat(
      "=== DASHBOARD BRIDGE EA v1.10 ===\n"
      "Account : %I64d (%s) | Equity: %.2f\n"
      "Global  : %s | OpenPos: %d | Pending: %d\n"
      "Cmds    : %d processed | Last: %s\n"
      "Sync    : %s UTC (Common\\Files\\trading_bridge)",
      AccountInfoInteger(ACCOUNT_LOGIN),
      (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "REAL" : "DEMO",
      AccountInfoDouble(ACCOUNT_EQUITY),
      gPaused ? "PAUSED" : "ACTIVE",
      PositionsTotal(), OrdersTotal(),
      g_cmdsProcessed, g_lastCmdSummary,
      BotBridge_IsoTime(g_lastStateWrite));
   Comment(hud);
}

//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   if(!BotBridge_IsLiveRuntime())
   {
      Print("[BRIDGE] Disabled in Strategy Tester.");
      return(INIT_SUCCEEDED);
   }

   // Ensure bridge subfolders exist inside Common\Files
   FolderCreate(BRIDGE_ROOT_DIR, FILE_COMMON);
   FolderCreate(BRIDGE_HEARTBEATS_DIR, FILE_COMMON);
   FolderCreate(BRIDGE_EVENTS_DIR, FILE_COMMON);
   FolderCreate(BRIDGE_COMMANDS_DIR, FILE_COMMON);
   FolderCreate(BRIDGE_ACKS_DIR, FILE_COMMON);

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetAsyncMode(false);

   BotBridge_SyncControlFromDisk(true);
   SaveControlStateToDisk();
   LoadExcursionsFromDisk();
   BuildWatchlist();
   UpdateExcursions();
   WriteStateSnapshot();
   ExportHistorySnapshot(true);

   EventSetMillisecondTimer(MathMax(100, InpTimerMs));

   BotBridge_LogLifecycle("BRIDGE_STARTED", InpMagicNumber, "Dashboard_Bridge_EA", _Symbol, _Period,
                          StringFormat("Bridge v1.10 online | Account=%I64d | Watchlist=%d symbols",
                                       AccountInfoInteger(ACCOUNT_LOGIN), ArraySize(g_watchSymbols)),
                          StringFormat("{\"version\":\"1.10\",\"timer_ms\":%d,\"state_sec\":%d,\"history_days\":%d,\"watchlist_count\":%d}",
                                       InpTimerMs, InpStateIntervalSec, InpHistoryDays, ArraySize(g_watchSymbols)));
   DrawHUD();
   PrintFormat("[BRIDGE OK] Dashboard_Bridge_EA v1.10 online (Poll=%dms, Watchlist=%d).",
               InpTimerMs, ArraySize(g_watchSymbols));
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   SaveExcursionsToDisk();
   if(!MQLInfoInteger(MQL_OPTIMIZATION)) Comment("");
   if(BotBridge_IsLiveRuntime())
      BotBridge_LogLifecycle("BRIDGE_STOPPED", InpMagicNumber, "Dashboard_Bridge_EA", _Symbol, _Period,
                             StringFormat("Bridge stopped: %s", BotBridge_DeinitReasonText(reason)),
                             StringFormat("{\"reason_code\":%d,\"cmds_processed\":%d}", reason, g_cmdsProcessed));
}

void OnTick()
{
   if(!BotBridge_IsLiveRuntime()) return;
   UpdateExcursions();
}

void OnTimer()
{
   if(!BotBridge_IsLiveRuntime()) return;

   PollCommands();

   datetime nowUtc = TimeGMT();
   if((nowUtc - g_lastStateWrite) >= MathMax(1, InpStateIntervalSec))
   {
      UpdateExcursions();
      WriteStateSnapshot();
      ExportHistorySnapshot(false);
      DrawHUD();
   }
}
//+------------------------------------------------------------------+
