//+------------------------------------------------------------------+
//|                                               PortfolioMA_EA.mq5 |
//|        Native Multi-Symbol 20/50/200 Trend Portfolio EA (TP > SL)|
//|   - Single-chart multi-symbol scanner (shared equity & caps)     |
//|   - Trend-filtered 20/50 EMA cross + 200 EMA + ADX/DI + HTF      |
//|   - Per-symbol, per-currency directional & global exposure caps  |
//|   - Strict TP > SL invariant, 15m Tester Equity CSV, Demo lock   |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.00"
#property description "Native Multi-Symbol 20/50/200 Moving Average Trend Portfolio EA."
#property description "Enforces per-symbol, per-currency directional, and global exposure caps,"
#property description "strict TP > SL risk/reward, closed-bar signals, and demo-first live safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

#define PMA_NEWS_CSV_FILE "mt5_high_impact_news.csv"

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_PMA_ENTRY_MODE
{
   PMA_TREND_FILTERED   = 0, // Trend-Filtered Crossover (20/50 cross + Close vs 200 MA)
   PMA_TRIPLE_ALIGNMENT = 1, // Triple Alignment (First bar where 20 > 50 > 200 or <)
   PMA_PULLBACK_TO_FAST = 2  // Pullback to Fast EMA (20>50>200 + Touch Fast EMA + Rejection Close)
};

enum ENUM_PMA_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   LOT_FIXED        = 1  // Fixed Lot Size
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Multi-Symbol Universe & Portfolio Caps ==="
input string             InpSymbolsCSV            = "EURUSDm,GBPUSDm,USDJPYm,EURJPYm,GBPJPYm,AUDJPYm,CADJPYm,CHFJPYm,AUDUSDm,USDCADm,USDCHFm,EURGBPm,EURCADm,EURAUDm,EURCHFm,NZDUSDm"; // Scanned Symbols CSV
input ENUM_TIMEFRAMES    InpSignalTF              = PERIOD_H1;             // Signal & Indicator Timeframe
input int                InpMaxGlobalPositions    = 5;                     // Max Simultaneous Open Positions (0 = Unlimited)
input int                InpMaxPerCurrency        = 2;                     // Max Net Same-Direction Exposure Per Currency (0 = Off)

input group "=== 2. Strategy: 20 / 50 / 200 Moving Averages ==="
input int                InpFastPeriod            = 20;                    // Fast MA Period
input int                InpSlowPeriod            = 50;                    // Slow MA Period
input int                InpTrendPeriod           = 200;                   // Trend Filter MA Period
input ENUM_MA_METHOD     InpMAMethod              = MODE_EMA;              // Moving Average Method
input ENUM_APPLIED_PRICE InpAppliedPrice          = PRICE_CLOSE;           // Applied Price
input ENUM_PMA_ENTRY_MODE InpEntryMode            = PMA_TREND_FILTERED;    // Entry Signal Mode
input bool               InpRequireSlowVsTrend    = true;                  // Crossover Mode: Also Require Slow MA vs 200 MA
input bool               InpRequireFastSlope      = false;                 // Require Fast MA Sloping in Signal Direction
input double             InpMinCrossSepATR        = 0.0;                   // Min |Fast[1] - Slow[1]| Separation (x ATR, 0 = Off)
input bool               InpCloseOnOppositeCross  = false;                 // Close Open Trade on Opposite 20/50 Cross

input group "=== 3. Trend Strength (ADX), Volatility & HTF Alignment ==="
input bool               InpUseADXFilter          = true;                  // Enable ADX Trend-Strength Filter
input int                InpADXPeriod             = 14;                    // ADX Period
input double             InpMinADX                = 22.0;                  // Minimum ADX to Allow Entry
input bool               InpRequireDIDirection    = true;                  // Require +DI > -DI (Buy) / -DI > +DI (Sell)
input bool               InpRequireRisingADX      = false;                 // Require ADX[1] > ADX[2] (Expanding Momentum)
input bool               InpUseATRExpansion       = false;                 // Require ATR[1] >= MinRatio * AvgATR
input int                InpATRBaselineBars       = 20;                    // ATR Baseline Averaging Window (Bars)
input double             InpMinATRRatio           = 1.00;                  // Minimum Current ATR / Baseline ATR Ratio
input bool               InpUseHTFTrendFilter     = false;                 // Enable Higher-Timeframe Trend Alignment
input ENUM_TIMEFRAMES    InpHTFTF                 = PERIOD_H4;             // HTF Timeframe (Must be > InpSignalTF)
input int                InpHTFFastEMA            = 20;                    // HTF Fast EMA Period
input int                InpHTFSlowEMA            = 50;                    // HTF Slow EMA Period
input int                InpHTFTrendEMA           = 200;                   // HTF Trend EMA Period
input bool               InpHTFRequireStack       = false;                 // HTF: True=20>50>200+Close>50, False=Close>50 & 20>50
input bool               InpUseD1TrendFilter      = false;                 // Enable Daily (D1) EMA Trend Filter
input int                InpD1EMAPeriod           = 50;                    // D1 EMA Period

input group "=== 4. Strict TP > SL, Risk & Active Management ==="
input int                InpATRPeriod             = 14;                    // ATR Period (Signal TF)
input double             InpATRMultiplierSL       = 1.5;                   // Stop Loss ATR Multiplier
input double             InpATRMultiplierTP       = 3.0;                   // Take Profit ATR Multiplier (Must be > SL)
input bool               InpUseBreakEven          = false;                 // Enable Break-Even Stop (Strictly >= 1.25R)
input double             InpBETriggerR            = 1.50;                  // Break-Even Trigger (R Multiple >= 1.25)
input double             InpBELockR               = 0.25;                  // Break-Even Locked Profit (R Multiple)
input bool               InpUseTrailingStop       = false;                 // Enable ATR Trailing Stop (Strictly >= 1.50R)
input double             InpTrailStartR           = 2.00;                  // Trailing Activation (R Multiple >= 1.50)
input double             InpTrailDistATR          = 1.50;                  // Trailing Stop Distance (ATR Multiple)
input double             InpTrailStepATR          = 0.25;                  // Minimum Trail Step (ATR Multiple)

input group "=== 5. Position Sizing, Spread & Circuit Breakers ==="
input ENUM_PMA_LOT_MODE  InpLotMode               = LOT_RISK_PERCENT;      // Position Sizing Mode
input double             InpRiskPercent           = 0.25;                  // Risk Per Trade (% Equity)
input double             InpFixedLots             = 0.01;                  // Fixed Lot Size
input double             InpMaxLotSize            = 3.0;                   // Maximum Allowed Lot Size
input double             InpMaxSpreadPips         = 3.0;                   // Max Absolute Spread (Pips, 0 = Off)
input double             InpMaxSpreadToSLPct      = 12.0;                  // Max Spread as % of SL Distance (0 = Off)
input int                InpCooldownBars          = 3;                     // Min Signal Bars Between Entries Per Symbol
input int                InpMaxConsecLossesSym    = 2;                     // Pause Symbol for Day After N Consec Losses (0 = Off)
input double             InpMaxDailyLossPct       = 2.5;                   // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong              InpMaxSlippagePoints     = 20;                    // Max Deviation / Slippage (Points)

input group "=== 6. Session, News & Safety Guards ==="
input bool               InpUseSessionFilter      = true;                  // Enable Trading Hours Filter (Broker Server Time)
input int                InpSessionStartHour      = 7;                     // Session Start Hour (0-23)
input int                InpSessionEndHour        = 19;                    // Session End Hour (0-23)
input bool               InpAvoidFridayLateEntry  = true;                  // Block New Entries Late on Friday
input int                InpFridayCutoffHour      = 17;                    // Friday Cutoff Hour (Broker Server Time)
input bool               InpUseNewsFilter         = false;                 // Enable Common\Files News Blackout Filter
input int                InpNewsBufferMins        = 20;                    // News Blackout Half-Window (+/- Minutes)
input bool               InpAllowLiveTrading      = false;                 // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber           = 2050210;               // EA Magic Number
input string             InpTradeComment          = "PortfolioMA";         // Order Comment
input bool               InpShowChartHUD          = true;                  // Display Portfolio HUD on Chart
input string             InpTesterEquityFile      = "";                    // Strategy Tester Equity CSV (Empty = Off)

//+------------------------------------------------------------------+
//| Structures                                                       |
//+------------------------------------------------------------------+
struct SPMASymSlot
{
   string   symbol;
   string   baseCcy;
   string   quoteCcy;
   double   pipSize;
   int      digits;
   double   point;
   int      hFast;
   int      hSlow;
   int      hTrend;
   int      hATR;
   int      hADX;
   int      hHTFFast;
   int      hHTFSlow;
   int      hHTFTrend;
   int      hD1EMA;
   datetime lastBarTime;
   datetime lastEntryBarTime;
   datetime closedBackoffUntil;
   datetime lastClosedLogTime;
   double   lastATR;
};

struct SPMAPosRisk
{
   ulong    ticket;
   string   symbol;
   int      dir;            // +1 BUY, -1 SELL
   double   openPrice;
   double   initialSL;
   double   initRiskDist;
   bool     beApplied;
};

struct SPMANewsEvent
{
   datetime eventTime;
   string   currency;
   int      importance;
   string   title;
};

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade         g_trade;
SPMASymSlot    g_syms[];
int            g_symCount         = 0;
SPMAPosRisk    g_posRisks[];
SPMANewsEvent  g_newsEvents[];
bool           g_newsLoaded       = false;
bool           g_newsWarned       = false;
bool           g_dailyHalted      = false;
datetime       g_lastHudTime      = 0;
int            g_eqCsvHandle      = INVALID_HANDLE;
datetime       g_lastEqBucketTime = 0;
bool           g_timerSet         = false;

//+------------------------------------------------------------------+
//| Helper: Parse Base & Quote Currencies from Symbol                |
//+------------------------------------------------------------------+
void ParseSymbolCurrencies(const string sym, string &outBase, string &outQuote)
{
   string up = sym;
   StringToUpper(up);

   bool firstSixAlpha = false;
   if(StringLen(up) >= 6)
   {
      firstSixAlpha = true;
      for(int i = 0; i < 6; i++)
      {
         ushort ch = StringGetCharacter(up, i);
         if(ch < 'A' || ch > 'Z')
         {
            firstSixAlpha = false;
            break;
         }
      }
   }

   if(firstSixAlpha)
   {
      outBase  = StringSubstr(up, 0, 3);
      outQuote = StringSubstr(up, 3, 3);
      return;
   }

   outBase  = SymbolInfoString(sym, SYMBOL_CURRENCY_BASE);
   outQuote = SymbolInfoString(sym, SYMBOL_CURRENCY_PROFIT);
   StringToUpper(outBase);
   StringToUpper(outQuote);

   if(StringLen(outBase) < 3)  outBase  = up;
   if(StringLen(outQuote) < 3) outQuote = "USD";
}

//+------------------------------------------------------------------+
//| News Filter: Load Common\Files\mt5_high_impact_news.csv          |
//+------------------------------------------------------------------+
void SortNewsEvents()
{
   int n = ArraySize(g_newsEvents);
   if(n <= 1) return;
   for(int gap = n >> 1; gap > 0; gap >>= 1)
   {
      for(int i = gap; i < n; i++)
      {
         SPMANewsEvent key = g_newsEvents[i];
         int j = i;
         while(j >= gap && g_newsEvents[j - gap].eventTime > key.eventTime)
         {
            g_newsEvents[j] = g_newsEvents[j - gap];
            j -= gap;
         }
         g_newsEvents[j] = key;
      }
   }
}

void LoadNewsCSV()
{
   ArrayResize(g_newsEvents, 0);
   g_newsLoaded = false;
   if(!InpUseNewsFilter || InpNewsBufferMins <= 0)
      return;

   if(!FileIsExist(PMA_NEWS_CSV_FILE, FILE_COMMON))
   {
      if(!g_newsWarned)
      {
         g_newsWarned = true;
         PrintFormat("[NEWS INFO] Common\\Files\\%s not found; news blackout inactive.", PMA_NEWS_CSV_FILE);
      }
      return;
   }

   int fh = FileOpen(PMA_NEWS_CSV_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE)
      return;

   int count = 0;
   int cap   = 256;
   ArrayResize(g_newsEvents, cap);

   while(!FileIsEnding(fh))
   {
      string line = FileReadString(fh);
      StringReplace(line, "\r", "");
      if(StringLen(line) < 8) continue;

      string cols[];
      if(StringSplit(line, ';', cols) < 4) continue;

      int imp = (int)StringToInteger(cols[2]);
      if(imp < 3) continue;

      string titleUp = cols[3];
      StringToUpper(titleUp);
      if(StringFind(titleUp, "CRUDE OIL") >= 0 || StringFind(titleUp, "NATURAL GAS") >= 0 ||
         StringFind(titleUp, "AUCTION") >= 0   || StringFind(titleUp, "WASDE") >= 0)
         continue;
      if((StringFind(titleUp, "SPEECH") >= 0 || StringFind(titleUp, "SPEAKS") >= 0) &&
         StringFind(titleUp, "POWELL") < 0 && StringFind(titleUp, "PRESS CONFERENCE") < 0)
         continue;

      string ccy = cols[1];
      StringTrimLeft(ccy);
      StringTrimRight(ccy);
      StringToUpper(ccy);

      if(count >= cap)
      {
         cap *= 2;
         ArrayResize(g_newsEvents, cap);
      }
      g_newsEvents[count].eventTime  = (datetime)StringToInteger(cols[0]);
      g_newsEvents[count].currency   = ccy;
      g_newsEvents[count].importance = imp;
      g_newsEvents[count].title      = cols[3];
      count++;
   }
   FileClose(fh);
   ArrayResize(g_newsEvents, count);
   SortNewsEvents();
   g_newsLoaded = (count > 0);
   PrintFormat("[NEWS CACHE] Loaded %d high-impact macro events for multi-symbol filtering.", count);
}

int NewsLowerBound(const datetime targetTime)
{
   int lo = 0, hi = ArraySize(g_newsEvents);
   while(lo < hi)
   {
      int mid = (lo + hi) >> 1;
      if(g_newsEvents[mid].eventTime < targetTime) lo = mid + 1;
      else hi = mid;
   }
   return(lo);
}

bool IsSymbolInNewsBlackout(const SPMASymSlot &slot, const datetime nowSrv, string &outReason)
{
   outReason = "";
   if(!InpUseNewsFilter || !g_newsLoaded || InpNewsBufferMins <= 0)
      return(false);

   int n = ArraySize(g_newsEvents);
   if(n == 0) return(false);

   long bufSec = (long)InpNewsBufferMins * 60;
   datetime fromT = nowSrv - (datetime)bufSec;
   datetime toT   = nowSrv + (datetime)bufSec;

   int idx = NewsLowerBound(fromT);
   for(int k = idx; k < n && g_newsEvents[k].eventTime <= toT; k++)
   {
      string ccy = g_newsEvents[k].currency;
      if(ccy == slot.baseCcy || ccy == slot.quoteCcy)
      {
         outReason = ccy + " " + g_newsEvents[k].title;
         return(true);
      }
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Release all indicator handles                                    |
//+------------------------------------------------------------------+
void ReleaseAllSymbols()
{
   for(int i = 0; i < g_symCount; i++)
   {
      if(g_syms[i].hFast     != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hFast);     g_syms[i].hFast     = INVALID_HANDLE; }
      if(g_syms[i].hSlow     != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hSlow);     g_syms[i].hSlow     = INVALID_HANDLE; }
      if(g_syms[i].hTrend    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hTrend);    g_syms[i].hTrend    = INVALID_HANDLE; }
      if(g_syms[i].hATR      != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hATR);      g_syms[i].hATR      = INVALID_HANDLE; }
      if(g_syms[i].hADX      != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hADX);      g_syms[i].hADX      = INVALID_HANDLE; }
      if(g_syms[i].hHTFFast  != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFFast);  g_syms[i].hHTFFast  = INVALID_HANDLE; }
      if(g_syms[i].hHTFSlow  != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFSlow);  g_syms[i].hHTFSlow  = INVALID_HANDLE; }
      if(g_syms[i].hHTFTrend != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFTrend); g_syms[i].hHTFTrend = INVALID_HANDLE; }
      if(g_syms[i].hD1EMA    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hD1EMA);    g_syms[i].hD1EMA    = INVALID_HANDLE; }
   }
   ArrayResize(g_syms, 0);
   g_symCount = 0;
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // 1. Demo-first safety lock
   long tradeMode = AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(tradeMode == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveTrading)
   {
      Print("[SAFETY BLOCK] Live/Real account detected while InpAllowLiveTrading=false. ",
            "Validate on Demo first or explicitly set InpAllowLiveTrading=true.");
      return(INIT_FAILED);
   }

   // 2. Validate configuration & strict TP > SL invariants
   if(InpFastPeriod <= 0 || InpSlowPeriod <= InpFastPeriod || InpTrendPeriod <= InpSlowPeriod)
   {
      Print("[CONFIG ERROR] Require 0 < FastPeriod < SlowPeriod < TrendPeriod.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpADXPeriod <= 0)
   {
      Print("[CONFIG ERROR] ATR and ADX periods must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRMultiplierSL <= 0.0 || InpATRMultiplierTP <= InpATRMultiplierSL)
   {
      Print("[CONFIG ERROR] Strict TP > SL violated: require 0 < InpATRMultiplierSL < InpATRMultiplierTP.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpUseBreakEven && (InpBETriggerR < 1.25 || InpBELockR < 0.0))
   {
      Print("[CONFIG ERROR] Sub-1R Break-Even forbidden: require InpBETriggerR >= 1.25 and InpBELockR >= 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpUseTrailingStop && (InpTrailStartR < 1.50 || InpTrailDistATR <= 0.0 || InpTrailStepATR <= 0.0))
   {
      Print("[CONFIG ERROR] Sub-1R Trailing forbidden: require InpTrailStartR >= 1.50 and positive trail distances.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpUseHTFTrendFilter)
   {
      if(PeriodSeconds(InpHTFTF) <= PeriodSeconds(InpSignalTF))
      {
         Print("[CONFIG ERROR] InpHTFTF must be strictly higher than InpSignalTF.");
         return(INIT_PARAMETERS_INCORRECT);
      }
      if(InpHTFFastEMA <= 0 || InpHTFSlowEMA <= InpHTFFastEMA || InpHTFTrendEMA <= InpHTFSlowEMA)
      {
         Print("[CONFIG ERROR] Require 0 < HTFFast < HTFSlow < HTFTrend.");
         return(INIT_PARAMETERS_INCORRECT);
      }
   }
   if(InpUseD1TrendFilter)
   {
      if(PeriodSeconds(PERIOD_D1) <= PeriodSeconds(InpSignalTF))
      {
         Print("[CONFIG ERROR] InpUseD1TrendFilter requires InpSignalTF < PERIOD_D1.");
         return(INIT_PARAMETERS_INCORRECT);
      }
      if(InpD1EMAPeriod <= 0)
      {
         Print("[CONFIG ERROR] InpD1EMAPeriod must be > 0.");
         return(INIT_PARAMETERS_INCORRECT);
      }
   }
   if(InpLotMode == LOT_RISK_PERCENT && (InpRiskPercent <= 0.0 || InpRiskPercent > 5.0))
   {
      Print("[CONFIG ERROR] InpRiskPercent must be in (0, 5.0].");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLotMode == LOT_FIXED && InpFixedLots <= 0.0)
   {
      Print("[CONFIG ERROR] InpFixedLots must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxLotSize <= 0.0)
   {
      Print("[CONFIG ERROR] InpMaxLotSize must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetAsyncMode(false);

   // 3. Initialize multi-symbol universe
   ArrayResize(g_syms, 0);
   g_symCount = 0;

   string rawParts[];
   int cnt = StringSplit(InpSymbolsCSV, ',', rawParts);
   for(int i = 0; i < cnt; i++)
   {
      string sym = rawParts[i];
      StringTrimLeft(sym);
      StringTrimRight(sym);
      if(StringLen(sym) == 0) continue;

      bool dup = false;
      for(int j = 0; j < g_symCount; j++)
      {
         if(g_syms[j].symbol == sym) { dup = true; break; }
      }
      if(dup) continue;

      if(!SymbolSelect(sym, true))
      {
         PrintFormat("[INIT WARN] Symbol '%s' unavailable or failed SymbolSelect — skipping.", sym);
         continue;
      }
      if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_DISABLED)
      {
         PrintFormat("[INIT WARN] Symbol '%s' trade mode disabled — skipping.", sym);
         continue;
      }

      int hF  = iMA(sym, InpSignalTF, InpFastPeriod,  0, InpMAMethod, InpAppliedPrice);
      int hS  = iMA(sym, InpSignalTF, InpSlowPeriod,  0, InpMAMethod, InpAppliedPrice);
      int hT  = iMA(sym, InpSignalTF, InpTrendPeriod, 0, InpMAMethod, InpAppliedPrice);
      int hA  = iATR(sym, InpSignalTF, InpATRPeriod);
      int hX  = iADX(sym, InpSignalTF, InpADXPeriod);
      int hHF = InpUseHTFTrendFilter ? iMA(sym, InpHTFTF, InpHTFFastEMA,  0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hHS = InpUseHTFTrendFilter ? iMA(sym, InpHTFTF, InpHTFSlowEMA,  0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hHT = InpUseHTFTrendFilter ? iMA(sym, InpHTFTF, InpHTFTrendEMA, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hD1 = InpUseD1TrendFilter  ? iMA(sym, PERIOD_D1, InpD1EMAPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;

      if(hF == INVALID_HANDLE || hS == INVALID_HANDLE || hT == INVALID_HANDLE ||
         hA == INVALID_HANDLE || hX == INVALID_HANDLE ||
         (InpUseHTFTrendFilter && (hHF == INVALID_HANDLE || hHS == INVALID_HANDLE || hHT == INVALID_HANDLE)) ||
         (InpUseD1TrendFilter  && hD1 == INVALID_HANDLE))
      {
         if(hF  != INVALID_HANDLE) IndicatorRelease(hF);
         if(hS  != INVALID_HANDLE) IndicatorRelease(hS);
         if(hT  != INVALID_HANDLE) IndicatorRelease(hT);
         if(hA  != INVALID_HANDLE) IndicatorRelease(hA);
         if(hX  != INVALID_HANDLE) IndicatorRelease(hX);
         if(hHF != INVALID_HANDLE) IndicatorRelease(hHF);
         if(hHS != INVALID_HANDLE) IndicatorRelease(hHS);
         if(hHT != INVALID_HANDLE) IndicatorRelease(hHT);
         if(hD1 != INVALID_HANDLE) IndicatorRelease(hD1);
         PrintFormat("[INIT WARN] Failed to create indicator handles for '%s' (err=%d) — skipping.", sym, GetLastError());
         continue;
      }

      int idx = g_symCount;
      ArrayResize(g_syms, idx + 1);
      g_syms[idx].symbol             = sym;
      ParseSymbolCurrencies(sym, g_syms[idx].baseCcy, g_syms[idx].quoteCcy);
      g_syms[idx].pipSize            = BotBridge_PipSize(sym);
      g_syms[idx].digits             = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      g_syms[idx].point              = SymbolInfoDouble(sym, SYMBOL_POINT);
      g_syms[idx].hFast              = hF;
      g_syms[idx].hSlow              = hS;
      g_syms[idx].hTrend             = hT;
      g_syms[idx].hATR               = hA;
      g_syms[idx].hADX               = hX;
      g_syms[idx].hHTFFast           = hHF;
      g_syms[idx].hHTFSlow           = hHS;
      g_syms[idx].hHTFTrend          = hHT;
      g_syms[idx].hD1EMA             = hD1;
      g_syms[idx].lastBarTime        = iTime(sym, InpSignalTF, 0);
      g_syms[idx].lastEntryBarTime   = 0;
      g_syms[idx].closedBackoffUntil = 0;
      g_syms[idx].lastClosedLogTime  = 0;
      g_syms[idx].lastATR            = 0.0;
      g_symCount++;
   }

   if(g_symCount == 0)
   {
      Print("[INIT ERROR] Zero valid symbols initialized from InpSymbolsCSV.");
      ReleaseAllSymbols();
      return(INIT_FAILED);
   }

   LoadNewsCSV();
   SyncPositionRiskCache();

   // 4. Strategy Tester 15m-bucket equity CSV export (disabled when empty or optimizing)
   g_eqCsvHandle      = INVALID_HANDLE;
   g_lastEqBucketTime = 0;
   g_timerSet         = false;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
      {
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
         datetime initT = TimeCurrent();
         if(initT > 0)
         {
            datetime initBucket = (initT / 900) * 900;
            if(initBucket > 0)
            {
               g_lastEqBucketTime = initBucket;
               FileWrite(g_eqCsvHandle, TimeToString(initBucket, TIME_DATE | TIME_MINUTES),
                         DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
                         DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
            }
         }
         g_timerSet = EventSetTimer(60);
      }
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "PortfolioMA_EA", _Symbol, InpSignalTF,
                       "ACTIVE", InpTradeComment, GetSymbolSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "PortfolioMA_EA", _Symbol, InpSignalTF,
                          StringFormat("%s | Syms=%d | TF=%s | ADX>=%.1f | SL=%.2fx TP=%.2fx | Risk=%.2f%%",
                                       InpTradeComment, g_symCount, EnumToString(InpSignalTF),
                                       InpMinADX, InpATRMultiplierSL, InpATRMultiplierTP, InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"symbols_count\":%d,\"signal_tf\":\"%s\","
                                       "\"max_global\":%d,\"max_ccy\":%d,\"min_adx\":%.1f,\"sl_atr\":%.2f,\"tp_atr\":%.2f,"
                                       "\"htf_filter\":%s,\"risk_pct\":%.2f,\"magic\":%I64u}",
                                       BotBridge_JsonEscape(InpTradeComment), g_symCount, EnumToString(InpSignalTF),
                                       InpMaxGlobalPositions, InpMaxPerCurrency, InpMinADX,
                                       InpATRMultiplierSL, InpATRMultiplierTP,
                                       BotBridge_JsonBool(InpUseHTFTrendFilter), InpRiskPercent, InpMagicNumber));

   PrintFormat("[INIT OK] %s v1.00 | %d symbols | TF=%s | MaxGlobal=%d | MaxPerCcy=%d | SL=%.2f ATR / TP=%.2f ATR | Magic=%I64u",
               InpTradeComment, g_symCount, EnumToString(InpSignalTF),
               InpMaxGlobalPositions, InpMaxPerCurrency,
               InpATRMultiplierSL, InpATRMultiplierTP, InpMagicNumber);

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_timerSet)
   {
      EventKillTimer();
      g_timerSet = false;
   }
   if(g_eqCsvHandle != INVALID_HANDLE)
   {
      datetime finalT = TimeCurrent();
      if(finalT > g_lastEqBucketTime)
         FileWrite(g_eqCsvHandle, TimeToString(finalT, TIME_DATE | TIME_MINUTES),
                   DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
                   DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
      FileFlush(g_eqCsvHandle);
      FileClose(g_eqCsvHandle);
      g_eqCsvHandle = INVALID_HANDLE;
   }
   ReleaseAllSymbols();
   ArrayResize(g_posRisks, 0);
   ArrayResize(g_newsEvents, 0);
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      Comment("");

   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "PortfolioMA_EA", _Symbol, InpSignalTF,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

//+------------------------------------------------------------------+
//| Record Strategy Tester 15m-bucket balance & equity CSV           |
//+------------------------------------------------------------------+
void RecordTesterEquityIfNewBucket()
{
   if(g_eqCsvHandle == INVALID_HANDLE) return;
   datetime nowT = TimeCurrent();
   if(nowT <= 0) return;
   datetime bucket = (nowT / 900) * 900;
   if(bucket == 0 || bucket <= g_lastEqBucketTime) return;
   g_lastEqBucketTime = bucket;
   FileWrite(g_eqCsvHandle, TimeToString(bucket, TIME_DATE | TIME_MINUTES),
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
}

void OnTimer()
{
   RecordTesterEquityIfNewBucket();
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   RecordTesterEquityIfNewBucket();

   if(InpUseBreakEven || InpUseTrailingStop)
      ManageOpenPositionsTicks();

   int minSigBars = MathMax(InpTrendPeriod + 5, InpADXPeriod + 5);
   if(InpUseATRExpansion)
      minSigBars = MathMax(minSigBars, InpATRBaselineBars + 5);
   int minHTFBars = InpHTFTrendEMA + 5;

   for(int i = 0; i < g_symCount; i++)
   {
      string sym = g_syms[i].symbol;
      if(Bars(sym, InpSignalTF) < minSigBars)
         continue;
      if(InpUseHTFTrendFilter && Bars(sym, InpHTFTF) < minHTFBars)
         continue;
      if(InpUseD1TrendFilter && Bars(sym, PERIOD_D1) < InpD1EMAPeriod + 5)
         continue;

      datetime barTime = iTime(sym, InpSignalTF, 0);
      if(barTime == 0)
         continue;

      if(g_syms[i].lastBarTime == 0)
      {
         g_syms[i].lastBarTime = barTime;
         continue;
      }

      if(barTime != g_syms[i].lastBarTime)
      {
         g_syms[i].lastBarTime = barTime;
         ProcessSymbolNewBar(i, barTime);
         g_lastHudTime = 0;
      }
   }

   if(InpShowChartHUD && !MQLInfoInteger(MQL_OPTIMIZATION))
   {
      datetime nowLocal = TimeLocal();
      if(nowLocal - g_lastHudTime >= 5)
      {
         g_lastHudTime = nowLocal;
         UpdateChartHUD();
      }
   }

   if(BotBridge_IsLiveRuntime())
   {
      double chartAtr = (g_symCount > 0) ? g_syms[0].lastATR : 0.0;
      BotBridge_Heartbeat(InpMagicNumber, "PortfolioMA_EA", _Symbol, InpSignalTF,
                          (g_dailyHalted ? "HALTED" : (IsWithinTradingWindow() ? "ACTIVE" : "OFF_SESSION")),
                          InpTradeComment, GetSymbolSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), chartAtr);
   }
}

//+------------------------------------------------------------------+
//| Per-symbol closed-bar evaluation                                 |
//+------------------------------------------------------------------+
void ProcessSymbolNewBar(const int symIdx, const datetime currentBarTime)
{
   string sym = g_syms[symIdx].symbol;

   double fast[], slow[], trend[], atr[], adx[], plusDI[], minusDI[];
   ArraySetAsSeries(fast,    true);
   ArraySetAsSeries(slow,    true);
   ArraySetAsSeries(trend,   true);
   ArraySetAsSeries(atr,     true);
   ArraySetAsSeries(adx,     true);
   ArraySetAsSeries(plusDI,  true);
   ArraySetAsSeries(minusDI, true);

   int atrNeed = InpUseATRExpansion ? MathMax(InpATRBaselineBars + 2, 4) : 3;
   if(CopyBuffer(g_syms[symIdx].hFast,  0, 0, 4, fast)    < 3 ||
      CopyBuffer(g_syms[symIdx].hSlow,  0, 0, 4, slow)    < 3 ||
      CopyBuffer(g_syms[symIdx].hTrend, 0, 0, 4, trend)   < 3 ||
      CopyBuffer(g_syms[symIdx].hATR,   0, 0, atrNeed, atr) < atrNeed ||
      CopyBuffer(g_syms[symIdx].hADX,   0, 0, 4, adx)     < 3 ||
      CopyBuffer(g_syms[symIdx].hADX,   1, 0, 4, plusDI)  < 3 ||
      CopyBuffer(g_syms[symIdx].hADX,   2, 0, 4, minusDI) < 3)
      return;

   double atr1 = atr[1];
   if(atr1 <= 0.0)
      return;
   g_syms[symIdx].lastATR = atr1;

   bool crossUp   = (fast[2] <= slow[2]) && (fast[1] > slow[1]);
   bool crossDown = (fast[2] >= slow[2]) && (fast[1] < slow[1]);

   // Optional exit on opposite 20/50 crossover
   if(InpCloseOnOppositeCross && HasSymbolPosition(sym))
   {
      if(crossDown)
         CloseSymbolPositions(symIdx, POSITION_TYPE_BUY, "Opposite 20/50 bearish crossover");
      if(crossUp)
         CloseSymbolPositions(symIdx, POSITION_TYPE_SELL, "Opposite 20/50 bullish crossover");
   }

   // Max 1 open position per symbol
   if(HasSymbolPosition(sym))
      return;

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      if(IsWithinTradingWindow())
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   double open1  = iOpen(sym, InpSignalTF, 1);
   double high1  = iHigh(sym, InpSignalTF, 1);
   double low1   = iLow(sym, InpSignalTF, 1);
   double close1 = iClose(sym, InpSignalTF, 1);
   if(open1 <= 0.0 || high1 <= 0.0 || low1 <= 0.0 || close1 <= 0.0)
      return;

   // 1. Evaluate 20/50/200 entry signal on closed bars [1], [2]
   int signal = EvaluateEntrySignal(fast, slow, trend, open1, high1, low1, close1, atr1, crossUp, crossDown);
   if(signal == 0)
      return;

   string sigDir = (signal > 0) ? "BUY" : "SELL";

   // 2. Session & Friday cutoff filter
   if(!IsWithinTradingWindow())
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "OFF_SESSION_OR_FRIDAY", sigDir);
      return;
   }

   // 3. Global portfolio cap & per-symbol cooldown
   if(InpMaxGlobalPositions > 0 && CountGlobalPositions() >= InpMaxGlobalPositions)
      return;

   if(InpCooldownBars > 0 && g_syms[symIdx].lastEntryBarTime > 0)
   {
      int barsSince = iBarShift(sym, InpSignalTF, g_syms[symIdx].lastEntryBarTime);
      if(barsSince >= 0 && barsSince < InpCooldownBars)
         return;
   }

   // 4. ADX trend-strength, DI direction & rising ADX filters
   if(InpUseADXFilter)
   {
      if(adx[1] < InpMinADX)
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                     "ADX_TOO_LOW", StringFormat("%s ADX=%.1f < %.1f", sigDir, adx[1], InpMinADX));
         return;
      }
      if(InpRequireDIDirection)
      {
         if((signal > 0 && plusDI[1] <= minusDI[1]) || (signal < 0 && minusDI[1] <= plusDI[1]))
         {
            BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                        "DI_DIRECTION_MISMATCH", StringFormat("%s +DI=%.1f -DI=%.1f", sigDir, plusDI[1], minusDI[1]));
            return;
         }
      }
      if(InpRequireRisingADX && adx[1] <= adx[2])
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                     "ADX_NOT_RISING", StringFormat("%s ADX %.1f <= %.1f", sigDir, adx[1], adx[2]));
         return;
      }
   }

   // 5. Volatility expansion filter
   if(InpUseATRExpansion && InpATRBaselineBars > 1)
   {
      double sumATR = 0.0;
      for(int k = 1; k <= InpATRBaselineBars; k++)
         sumATR += atr[k];
      double avgATR = sumATR / InpATRBaselineBars;
      if(avgATR > 0.0 && (atr1 / avgATR) < InpMinATRRatio)
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                     "ATR_EXPANSION_FAIL", StringFormat("%s ratio=%.2f < %.2f", sigDir, atr1 / avgATR, InpMinATRRatio));
         return;
      }
   }

   // 6. Optional HTF trend filter (closed HTF bar [1])
   if(InpUseHTFTrendFilter)
   {
      if(!CheckHTFTrendAlignment(symIdx, signal))
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "HTF_TREND_MISMATCH", sigDir);
         return;
      }
   }

   // 6b. Optional Daily (D1) EMA trend filter (closed D1 bar [1])
   if(InpUseD1TrendFilter)
   {
      if(!CheckD1TrendAlignment(symIdx, signal))
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "D1_TREND_MISMATCH", sigDir);
         return;
      }
   }

   // 7. Per-currency directional exposure cap
   string ccyReason = "";
   if(!CheckCurrencyExposureCap(g_syms[symIdx], signal, ccyReason))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "CURRENCY_EXPOSURE_CAP", ccyReason);
      return;
   }

   // 8. Account daily loss & per-symbol consecutive loss circuit breakers
   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      BotBridge_LogRiskGuard(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct));
      return;
   }
   g_dailyHalted = false;

   if(InpMaxConsecLossesSym > 0 && GetDailySymbolConsecLosses(sym) >= InpMaxConsecLossesSym)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                  "SYM_CONSEC_LOSS_PAUSE", sigDir);
      return;
   }

   // 9. Optional news blackout
   string newsReason = "";
   if(IsSymbolInNewsBlackout(g_syms[symIdx], TimeCurrent(), newsReason))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "NEWS_BLACKOUT", newsReason);
      return;
   }

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   // 10. SL/TP, spread guards, tradability & lot sizing
   double minStop = GetSymbolMinStopDist(sym);
   double slDist  = MathMax(atr1 * InpATRMultiplierSL, minStop);
   double tpDist  = MathMax(atr1 * InpATRMultiplierTP, minStop);
   if(tpDist <= slDist)
      return;

   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return;

   double pipSize    = g_syms[symIdx].pipSize;
   double spreadPx   = ask - bid;
   double spreadPips = (pipSize > 0.0) ? (spreadPx / pipSize) : 0.0;

   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                  "SPREAD_TOO_WIDE", StringFormat("%.2fp > %.2fp", spreadPips, InpMaxSpreadPips));
      return;
   }
   if(InpMaxSpreadToSLPct > 0.0 && ((spreadPx / slDist) * 100.0 > InpMaxSpreadToSLPct))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                  "SPREAD_SL_PCT", StringFormat("%.1f%% > %.1f%%", (spreadPx / slDist) * 100.0, InpMaxSpreadToSLPct));
      return;
   }

   double lots = CalculateSymbolLotSize(sym, slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, "LOT_SIZE_ZERO", sigDir);
      return;
   }

   if(!IsSymbolTradableAndFresh(sym))
      return;
   if(TimeCurrent() < g_syms[symIdx].closedBackoffUntil)
      return;

   ENUM_ORDER_TYPE orderType  = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double          entryPrice = (signal > 0) ? ask : bid;
   double marginReq = 0.0;
   if(!OrderCalcMargin(orderType, sym, lots, entryPrice, marginReq))
      return;
   if(marginReq > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                  "MARGIN_INSUFFICIENT", StringFormat("need=%.2f free=%.2f", marginReq, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
   }

   int    digits = g_syms[symIdx].digits;
   double sl = (signal > 0) ? NormalizeDouble(entryPrice - slDist, digits)
                            : NormalizeDouble(entryPrice + slDist, digits);
   double tp = (signal > 0) ? NormalizeDouble(entryPrice + tpDist, digits)
                            : NormalizeDouble(entryPrice - tpDist, digits);

   g_trade.SetTypeFillingBySymbol(sym);
   bool ok = (signal > 0)
             ? g_trade.Buy(lots, sym, entryPrice, sl, tp, InpTradeComment)
             : g_trade.Sell(lots, sym, entryPrice, sl, tp, InpTradeComment);

   if(ok)
   {
      g_syms[symIdx].lastEntryBarTime = currentBarTime;
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double actualRiskDist = (sl > 0.0) ? MathAbs(fillP - sl) : slDist;
      RegisterPositionRisk(sym, signal, fillP, sl, actualRiskDist);

      string featJson = StringFormat(
         "{\"strategy_family\":\"PortfolioMA\",\"entry_mode\":\"%s\",\"adx\":%.2f,\"plus_di\":%.2f,\"minus_di\":%.2f,"
         "\"atr_pips\":%.2f,\"tp_sl_ratio\":%.2f}",
         EnumToString(InpEntryMode), adx[1], plusDI[1], minusDI[1],
         (pipSize > 0.0 ? atr1 / pipSize : 0.0), tpDist / slDist);

      PrintFormat("[PORTFOLIO MA OK] %s %.2f %s @ %.*f | SL=%.*f | TP=%.*f (%.2fR) | ADX=%.1f",
                  sigDir, lots, sym, digits, fillP, digits, sl, digits, tp, tpDist / slDist, adx[1]);

      BotBridge_LogTradeOpen(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, tk,
                             sigDir, lots, entryPrice, fillP, sl, tp,
                             spreadPips, atr1, InpTradeComment, featJson, pipSize);
   }
   else
   {
      uint rc = g_trade.ResultRetcode();
      if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
      {
         HandleMarketClosedRetcode(symIdx, "ENTRY", rc, g_trade.ResultRetcodeDescription());
         return;
      }
      PrintFormat("[PORTFOLIO MA FAIL] %s %.2f %s | Retcode=%u (%s)",
                  sigDir, lots, sym, rc, g_trade.ResultRetcodeDescription());
      BotBridge_LogOrderError(InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, sigDir,
                              rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                              entryPrice, lots, sl, tp, InpTradeComment);
   }
}

//+------------------------------------------------------------------+
//| Evaluate 20/50/200 signal on closed bars [1] and [2]             |
//+------------------------------------------------------------------+
int EvaluateEntrySignal(const double &fast[], const double &slow[], const double &trend[],
                        const double open1, const double high1, const double low1, const double close1,
                        const double atr1, const bool crossUp, const bool crossDown)
{
   int signal = 0;

   if(InpEntryMode == PMA_TREND_FILTERED)
   {
      bool bullTrend = (close1 > trend[1]) && (!InpRequireSlowVsTrend || slow[1] > trend[1]);
      bool bearTrend = (close1 < trend[1]) && (!InpRequireSlowVsTrend || slow[1] < trend[1]);

      if(crossUp && bullTrend)        signal = 1;
      else if(crossDown && bearTrend) signal = -1;
   }
   else if(InpEntryMode == PMA_TRIPLE_ALIGNMENT)
   {
      bool bullNow  = (fast[1] > slow[1]) && (slow[1] > trend[1]);
      bool bullPrev = (fast[2] > slow[2]) && (slow[2] > trend[2]);
      bool bearNow  = (fast[1] < slow[1]) && (slow[1] < trend[1]);
      bool bearPrev = (fast[2] < slow[2]) && (slow[2] < trend[2]);

      if(bullNow && !bullPrev)      signal = 1;
      else if(bearNow && !bearPrev) signal = -1;
   }
   else // PMA_PULLBACK_TO_FAST
   {
      bool bullStack = (fast[1] > slow[1]) && (slow[1] > trend[1]);
      bool bearStack = (fast[1] < slow[1]) && (slow[1] < trend[1]);

      if(bullStack && low1 <= fast[1] && close1 > fast[1] && close1 > open1)
         signal = 1;
      else if(bearStack && high1 >= fast[1] && close1 < fast[1] && close1 < open1)
         signal = -1;
   }

   if(signal == 0)
      return(0);

   if(InpRequireFastSlope)
   {
      if(signal > 0 && fast[1] <= fast[2]) return(0);
      if(signal < 0 && fast[1] >= fast[2]) return(0);
   }

   if(InpMinCrossSepATR > 0.0 && atr1 > 0.0)
   {
      double sep = MathAbs(fast[1] - slow[1]) / atr1;
      if(sep < InpMinCrossSepATR)
         return(0);
   }

   return(signal);
}

//+------------------------------------------------------------------+
//| Check Higher-Timeframe Trend Alignment (closed bar [1])          |
//+------------------------------------------------------------------+
bool CheckHTFTrendAlignment(const int symIdx, const int signal)
{
   double hFast[], hSlow[], hTrend[];
   ArraySetAsSeries(hFast,  true);
   ArraySetAsSeries(hSlow,  true);
   ArraySetAsSeries(hTrend, true);

   if(CopyBuffer(g_syms[symIdx].hHTFFast,  0, 0, 3, hFast)  < 2 ||
      CopyBuffer(g_syms[symIdx].hHTFSlow,  0, 0, 3, hSlow)  < 2 ||
      CopyBuffer(g_syms[symIdx].hHTFTrend, 0, 0, 3, hTrend) < 2)
      return(false);

   double hClose1 = iClose(g_syms[symIdx].symbol, InpHTFTF, 1);
   if(hClose1 <= 0.0 || hFast[1] <= 0.0 || hSlow[1] <= 0.0 || hTrend[1] <= 0.0)
      return(false);

   if(InpHTFRequireStack)
   {
      if(signal > 0)
         return(hFast[1] > hSlow[1] && hSlow[1] > hTrend[1] && hClose1 > hSlow[1]);
      else
         return(hFast[1] < hSlow[1] && hSlow[1] < hTrend[1] && hClose1 < hSlow[1]);
   }

   if(signal > 0)
      return(hClose1 > hSlow[1] && hFast[1] > hSlow[1]);
   return(hClose1 < hSlow[1] && hFast[1] < hSlow[1]);
}

//+------------------------------------------------------------------+
//| Check Daily (D1) EMA Trend Alignment (closed D1 bar [1])         |
//+------------------------------------------------------------------+
bool CheckD1TrendAlignment(const int symIdx, const int signal)
{
   double d1Ema[];
   ArraySetAsSeries(d1Ema, true);
   if(CopyBuffer(g_syms[symIdx].hD1EMA, 0, 0, 3, d1Ema) < 2)
      return(false);

   double d1Close1 = iClose(g_syms[symIdx].symbol, PERIOD_D1, 1);
   if(d1Close1 <= 0.0 || d1Ema[1] <= 0.0)
      return(false);

   if(signal > 0)
      return(d1Close1 > d1Ema[1]);
   return(d1Close1 < d1Ema[1]);
}

//+------------------------------------------------------------------+
//| Per-Currency Net Directional Exposure Cap                        |
//+------------------------------------------------------------------+
bool CheckCurrencyExposureCap(const SPMASymSlot &candSlot, const int candDir, string &outReason)
{
   outReason = "";
   if(InpMaxPerCurrency <= 0)
      return(true);

   int baseNet  = 0;
   int quoteNet = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      string pSym = PositionGetString(POSITION_SYMBOL);
      int pDir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;

      string pBase = "", pQuote = "";
      ParseSymbolCurrencies(pSym, pBase, pQuote);

      if(pBase == candSlot.baseCcy)   baseNet  += pDir;
      if(pQuote == candSlot.baseCcy)  baseNet  -= pDir;
      if(pBase == candSlot.quoteCcy)  quoteNet += pDir;
      if(pQuote == candSlot.quoteCcy) quoteNet -= pDir;
   }

   int candBaseDir  = candDir;
   int candQuoteDir = -candDir;

   if((candBaseDir > 0 && baseNet >= InpMaxPerCurrency) ||
      (candBaseDir < 0 && baseNet <= -InpMaxPerCurrency))
   {
      outReason = StringFormat("%s net=%d (cap %d)", candSlot.baseCcy, baseNet, InpMaxPerCurrency);
      return(false);
   }

   if((candQuoteDir > 0 && quoteNet >= InpMaxPerCurrency) ||
      (candQuoteDir < 0 && quoteNet <= -InpMaxPerCurrency))
   {
      outReason = StringFormat("%s net=%d (cap %d)", candSlot.quoteCcy, quoteNet, InpMaxPerCurrency);
      return(false);
   }

   return(true);
}

//+------------------------------------------------------------------+
//| Position Risk Cache (Preserves Initial 1R for >1R BE/Trailing)   |
//+------------------------------------------------------------------+
void SyncPositionRiskCache()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(FindPosRiskIndex(tk) >= 0) continue;

      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL);
      if(sl > 0.0 && MathAbs(op - sl) > 0.0)
      {
         int n = ArraySize(g_posRisks);
         ArrayResize(g_posRisks, n + 1);
         g_posRisks[n].ticket       = tk;
         g_posRisks[n].symbol       = PositionGetString(POSITION_SYMBOL);
         g_posRisks[n].dir          = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
         g_posRisks[n].openPrice    = op;
         g_posRisks[n].initialSL    = sl;
         g_posRisks[n].initRiskDist = MathAbs(op - sl);
         g_posRisks[n].beApplied    = false;
      }
   }
}

int FindPosRiskIndex(const ulong ticket)
{
   for(int i = 0; i < ArraySize(g_posRisks); i++)
      if(g_posRisks[i].ticket == ticket) return(i);
   return(-1);
}

void RegisterPositionRisk(const string sym, const int dir, const double fillPrice, const double sl, const double slDist)
{
   ulong foundTk = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) == sym)
      {
         foundTk = tk;
         break;
      }
   }
   if(foundTk == 0) return;

   int idx = FindPosRiskIndex(foundTk);
   if(idx < 0)
   {
      idx = ArraySize(g_posRisks);
      ArrayResize(g_posRisks, idx + 1);
   }
   g_posRisks[idx].ticket       = foundTk;
   g_posRisks[idx].symbol       = sym;
   g_posRisks[idx].dir          = dir;
   g_posRisks[idx].openPrice    = fillPrice;
   g_posRisks[idx].initialSL    = sl;
   g_posRisks[idx].initRiskDist = slDist;
   g_posRisks[idx].beApplied    = false;
}

void PruneClosedPositionRisks()
{
   for(int i = ArraySize(g_posRisks) - 1; i >= 0; i--)
   {
      if(!PositionSelectByTicket(g_posRisks[i].ticket))
      {
         int last = ArraySize(g_posRisks) - 1;
         if(i != last) g_posRisks[i] = g_posRisks[last];
         ArrayResize(g_posRisks, last);
      }
   }
}

//+------------------------------------------------------------------+
//| Tick-Safe Break-Even & Trailing Stop (>= 1.25R / >= 1.50R only)  |
//+------------------------------------------------------------------+
void ManageOpenPositionsTicks()
{
   PruneClosedPositionRisks();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      string sym  = PositionGetString(POSITION_SYMBOL);
      int    sIdx = FindSymSlotIndex(sym);
      if(!IsSymbolTradableAndFresh(sym)) continue;
      if(sIdx >= 0 && TimeCurrent() < g_syms[sIdx].closedBackoffUntil) continue;

      int rIdx = FindPosRiskIndex(tk);
      if(rIdx < 0)
      {
         SyncPositionRiskCache();
         rIdx = FindPosRiskIndex(tk);
         if(rIdx < 0) continue;
      }

      double riskDist = g_posRisks[rIdx].initRiskDist;
      if(riskDist <= 0.0) continue;

      int    dir    = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double openP  = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL  = PositionGetDouble(POSITION_SL);
      double curTP  = PositionGetDouble(POSITION_TP);
      double newSL  = curSL;

      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0) continue;

      int    digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double pt      = SymbolInfoDouble(sym, SYMBOL_POINT);
      double minStop = GetSymbolMinStopDist(sym);
      double freeze  = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL) * pt;
      double atrDist = (sIdx >= 0) ? g_syms[sIdx].lastATR : 0.0;

      bool isBEMove = false, isTrailMove = false;

      if(dir > 0)
      {
         double favMove = bid - openP;
         if(InpUseBreakEven && !g_posRisks[rIdx].beApplied && favMove >= InpBETriggerR * riskDist)
         {
            double beSL = NormalizeDouble(openP + InpBELockR * riskDist, digits);
            if(beSL > newSL && (bid - beSL) >= minStop) { newSL = beSL; isBEMove = true; }
         }
         if(InpUseTrailingStop && atrDist > 0.0 && favMove >= InpTrailStartR * riskDist)
         {
            double trSL = NormalizeDouble(bid - InpTrailDistATR * atrDist, digits);
            if(trSL > openP && (trSL - newSL) >= InpTrailStepATR * atrDist && (bid - trSL) >= minStop)
            {
               newSL = trSL;
               isTrailMove = true;
            }
         }
         if(newSL > curSL + pt && (curSL == 0.0 || MathAbs(bid - curSL) > freeze))
         {
            if(g_trade.PositionModify(tk, newSL, curTP))
            {
               if(isBEMove) g_posRisks[rIdx].beApplied = true;
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : "TRADE_BE_MOVED",
                                        InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, tk, "BUY",
                                        StringFormat("SL %.*f -> %.*f", digits, curSL, digits, newSL));
            }
            else
            {
               uint rc = g_trade.ResultRetcode();
               if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                  HandleMarketClosedRetcode(sIdx, "SL_MODIFY", rc, g_trade.ResultRetcodeDescription());
            }
         }
      }
      else
      {
         double favMove = openP - ask;
         if(InpUseBreakEven && !g_posRisks[rIdx].beApplied && favMove >= InpBETriggerR * riskDist)
         {
            double beSL = NormalizeDouble(openP - InpBELockR * riskDist, digits);
            if((newSL == 0.0 || beSL < newSL) && (beSL - ask) >= minStop) { newSL = beSL; isBEMove = true; }
         }
         if(InpUseTrailingStop && atrDist > 0.0 && favMove >= InpTrailStartR * riskDist)
         {
            double trSL = NormalizeDouble(ask + InpTrailDistATR * atrDist, digits);
            if(trSL < openP && (newSL == 0.0 || (newSL - trSL) >= InpTrailStepATR * atrDist) && (trSL - ask) >= minStop)
            {
               newSL = trSL;
               isTrailMove = true;
            }
         }
         if(newSL > 0.0 && (curSL == 0.0 || newSL < curSL - pt) && (curSL == 0.0 || MathAbs(curSL - ask) > freeze))
         {
            if(g_trade.PositionModify(tk, newSL, curTP))
            {
               if(isBEMove) g_posRisks[rIdx].beApplied = true;
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : "TRADE_BE_MOVED",
                                        InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF, tk, "SELL",
                                        StringFormat("SL %.*f -> %.*f", digits, curSL, digits, newSL));
            }
            else
            {
               uint rc = g_trade.ResultRetcode();
               if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                  HandleMarketClosedRetcode(sIdx, "SL_MODIFY", rc, g_trade.ResultRetcodeDescription());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Close open positions for a given symbol and direction            |
//+------------------------------------------------------------------+
void CloseSymbolPositions(const int symIdx, const ENUM_POSITION_TYPE targetType, const string reason)
{
   string sym = g_syms[symIdx].symbol;
   if(!IsSymbolTradableAndFresh(sym) || TimeCurrent() < g_syms[symIdx].closedBackoffUntil)
      return;

   g_trade.SetTypeFillingBySymbol(sym);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != targetType) continue;

      double vol  = PositionGetDouble(POSITION_VOLUME);
      double prof = PositionGetDouble(POSITION_PROFIT);
      string dirStr = (targetType == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      if(g_trade.PositionClose(tk))
      {
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "PortfolioMA_EA", sym, InpSignalTF,
                                  tk, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f}", tk, vol, prof));
      }
      else
      {
         uint rc = g_trade.ResultRetcode();
         if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
         {
            HandleMarketClosedRetcode(symIdx, "SIGNAL_EXIT", rc, g_trade.ResultRetcodeDescription());
            break;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Helpers: Position counts, Sizing, Spread, Session & Breakers     |
//+------------------------------------------------------------------+
int FindSymSlotIndex(const string sym)
{
   for(int i = 0; i < g_symCount; i++)
      if(g_syms[i].symbol == sym) return(i);
   return(-1);
}

bool HasSymbolPosition(const string sym)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) == sym)
         return(true);
   }
   return(false);
}

int CountGlobalPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      count++;
   }
   return(count);
}

bool IsSymbolTradableAndFresh(const string sym)
{
   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   MqlTick tick;
   if(!SymbolInfoTick(sym, tick))
      return(false);
   datetime nowT = TimeCurrent();
   if(tick.time <= 0 || (nowT - tick.time) > 300)
      return(false);
   if(tick.ask <= 0.0 || tick.bid <= 0.0 || tick.ask < tick.bid)
      return(false);
   return(true);
}

void HandleMarketClosedRetcode(const int symIdx, const string opTag, const uint rc, const string desc)
{
   if(symIdx < 0 || symIdx >= g_symCount) return;
   datetime nowT = TimeCurrent();
   g_syms[symIdx].closedBackoffUntil = nowT + 60;
   if(rc != TRADE_RETCODE_NO_CHANGES && (nowT - g_syms[symIdx].lastClosedLogTime) >= 3600)
   {
      g_syms[symIdx].lastClosedLogTime = nowT;
      PrintFormat("[%s SKIP] %s paused 60s | rc=%u (%s)", opTag, g_syms[symIdx].symbol, rc, desc);
   }
}

double CalculateSymbolLotSize(const string sym, const double slDistPrice)
{
   double volMin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0)
      return(0.0);

   double rawLots = InpFixedLots;
   if(InpLotMode == LOT_RISK_PERCENT)
   {
      if(slDistPrice <= 0.0)
         return(0.0);

      double tickSize  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0)
         return(0.0);

      double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney   = equity * (InpRiskPercent / 100.0);
      double moneyPerLot = (slDistPrice / tickSize) * tickValue;
      if(moneyPerLot <= 0.0)
         return(0.0);

      rawLots = riskMoney / moneyPerLot;
   }

   double cappedMax = MathMin(volMax, InpMaxLotSize);
   double stepped   = MathFloor(rawLots / volStep) * volStep;

   if(stepped < volMin)
   {
      if(InpLotMode == LOT_FIXED)
         stepped = volMin;
      else
         return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep) * volStep;

   int volDigits = 0;
   double v = volStep;
   while(volDigits < 8 && MathAbs(v - MathRound(v)) > 1e-8)
   {
      v *= 10.0;
      volDigits++;
   }
   return(NormalizeDouble(stepped, volDigits));
}

int GetDailySymbolConsecLosses(const string sym)
{
   datetime dayStart = GetServerDayStart();
   if(!HistorySelect(dayStart, TimeCurrent()))
      return(0);

   int consec = 0;
   int deals  = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != sym) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(d, DEAL_PROFIT)
                    + HistoryDealGetDouble(d, DEAL_SWAP)
                    + HistoryDealGetDouble(d, DEAL_COMMISSION);
         if(net < 0.0)      consec++;
         else if(net > 0.0) consec = 0;
      }
   }
   return(consec);
}

bool IsDailyLossLimitHit(double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(InpMaxDailyLossPct <= 0.0)
      return(false);

   datetime dayStart = GetServerDayStart();
   double realizedToday = 0.0;

   if(HistorySelect(dayStart, TimeCurrent()))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
         {
            realizedToday += HistoryDealGetDouble(d, DEAL_PROFIT)
                           + HistoryDealGetDouble(d, DEAL_SWAP)
                           + HistoryDealGetDouble(d, DEAL_COMMISSION);
         }
      }
   }

   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double floatingPnL = AccountInfoDouble(ACCOUNT_PROFIT);
   double dayStartBal = balance - realizedToday;
   if(dayStartBal <= 0.0)
      return(false);

   outDailyPnLPct = ((realizedToday + floatingPnL) / dayStartBal) * 100.0;
   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

datetime GetServerDayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return(StructToTime(dt));
}

bool IsWithinTradingWindow()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return(false);

   if(!InpUseSessionFilter)
      return(true);

   if(InpSessionStartHour <= InpSessionEndHour)
      return(dt.hour >= InpSessionStartHour && dt.hour < InpSessionEndHour);

   return(dt.hour >= InpSessionStartHour || dt.hour < InpSessionEndHour);
}

double GetSymbolSpreadPips(const string sym, const double pipSize)
{
   if(pipSize <= 0.0) return(0.0);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return(0.0);
   return((ask - bid) / pipSize);
}

double GetSymbolMinStopDist(const string sym)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   long   lv = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   return((lv + 2) * pt);
}

//+------------------------------------------------------------------+
//| On-Chart Portfolio Status HUD                                    |
//+------------------------------------------------------------------+
void UpdateChartHUD()
{
   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);
   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";

   string hud = StringFormat(
      "%s v1.00 [%s] | Syms=%d | TF=%s | Mode=%s\n"
      "SL=%.2fx ATR | TP=%.2fx ATR | ADX>=%.1f | HTF=%s\n"
      "Open Positions: %d/%d | MaxPerCcy=%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, g_symCount, EnumToString(InpSignalTF), EnumToString(InpEntryMode),
      InpATRMultiplierSL, InpATRMultiplierTP, InpMinADX, (InpUseHTFTrendFilter ? EnumToString(InpHTFTF) : "OFF"),
      CountGlobalPositions(), InpMaxGlobalPositions, InpMaxPerCurrency, dailyPnLPct,
      (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[HALTED]" : (IsWithinTradingWindow() ? "[ACTIVE]" : "[OFF-SESSION]")))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
