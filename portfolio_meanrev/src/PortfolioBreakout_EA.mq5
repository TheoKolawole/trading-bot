//+------------------------------------------------------------------+
//|                                          PortfolioBreakout_EA.mq5|
//|     Native Multi-Symbol Institutional Breakout Portfolio (TP > SL) |
//|   - Mode 0: Bollinger/Keltner Volatility-Squeeze Breakout        |
//|   - Mode 1: Asian-Box Judas Fakeout -> Continuation              |
//|   - HTF H4 (+ optional H1) Trend/ADX/DI Alignment & Caps         |
//|   - Strict TP > SL (>= 1.6R), 0 partials, >=1.25R BE, 15m Eq CSV |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.00"
#property description "Native Multi-Symbol Institutional Breakout Portfolio EA (TP > SL)."
#property description "Supports Volatility-Squeeze Breakout and Asian-Box Judas Fakeout Continuation,"
#property description "multi-TF trend/ADX/DI alignment, currency/global caps, and demo-first safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

#define PBRK_NEWS_CSV_FILE "mt5_high_impact_news.csv"

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_PBRK_ENGINE_MODE
{
   PBRK_SQUEEZE_BREAKOUT = 0, // Engine 0: BB/Keltner Volatility-Squeeze Breakout
   PBRK_ASIAN_JUDAS_CONT = 1  // Engine 1: Asian-Box Judas Fakeout -> Continuation
};

enum ENUM_PBRK_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   LOT_FIXED        = 1  // Fixed Lot Size
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Multi-Symbol Universe & Portfolio Caps ==="
input string               InpSymbolsCSV          = "USDJPYm,EURJPYm,GBPJPYm,AUDJPYm,CADJPYm,EURUSDm,GBPUSDm,NZDUSDm,USDCADm,XAUUSDm,USTECm,US500m,JP225m"; // Scanned Symbols CSV
input ENUM_TIMEFRAMES      InpSignalTF            = PERIOD_H1;             // Signal & Trade Management Timeframe
input int                  InpMaxGlobalPositions  = 4;                     // Max Simultaneous Open Positions (0 = Unlimited)
input int                  InpMaxPerCurrency      = 1;                     // Max Net Same-Direction Exposure Per Currency (0 = Off)

input group "=== 2. Breakout Engine Selection & Trigger Rules ==="
input ENUM_PBRK_ENGINE_MODE InpEngineMode         = PBRK_SQUEEZE_BREAKOUT; // Institutional Breakout Engine Mode
input int                  InpBBPeriod            = 20;                    // Bollinger / Keltner Period
input double               InpBBDeviation         = 2.0;                   // Bollinger Bands StdDev Multiplier
input int                  InpATRPeriod           = 14;                    // Signal-TF ATR Period
input int                  InpSqueezeLookback     = 5;                     // Squeeze: Lookback Bars [2..N+1] for Compression
input double               InpMaxSqueezeWidthATR  = 3.00;                  // Squeeze: Max BBWidth/ATR Ratio for Compression
input bool                 InpUseKeltnerSqueeze   = false;                 // Squeeze: Also Require BB Inside Keltner Channel
input double               InpKeltnerATRMult      = 1.50;                  // Keltner Channel ATR Multiplier (Half-Width)
input bool                 InpRequireFreshBreak   = true;                  // Squeeze: Require Bar[2] Closed Inside BB Band
input double               InpMinBodyATR          = 0.35;                  // Min Directional Bar[1] Body (x ATR, 0 = Off)
input double               InpMinClosePosPct      = 0.55;                  // Min Rejection/Momentum Close Position in Bar[1] (0 = Off)
input double               InpMaxBarRangeATR      = 2.60;                  // Max Bar[1] High-Low Range (x ATR, 0 = Off)

input group "=== 3. Engine 1: Asian-Box Judas Fakeout Parameters ==="
input int                  InpAsianStartHour      = 0;                     // Asian Box Start Hour (Server/UTC Time)
input int                  InpAsianEndHour        = 7;                     // Asian Box End / London Open Hour
input int                  InpJudasCutoffHour     = 16;                    // Judas Window End Hour (No New Entries After)
input int                  InpMinBoxBars          = 6;                     // Min Bars Inside Asian Box (Skip Holidays)
input double               InpMinBoxATR           = 0.80;                  // Min Asian Box Height (x ATR)
input double               InpMaxBoxATR           = 5.50;                  // Max Asian Box Height (x ATR, 0 = Off)
input double               InpJudasSweepATR       = 0.05;                  // Min Sweep Pierce Beyond Box Edge (x ATR)
input bool                 InpJudasCleanSideOnly  = true;                  // Require Opposite Asian Box Edge Unswept
input double               InpJudasMaxChaseBox    = 0.50;                  // Max Close Overshoot Past Opposite Box (x Box, 0 = Off)

input group "=== 4. Higher-Timeframe & Signal Trend Alignment ==="
input bool                 InpUseHTFAlign         = true;                  // Enforce Higher-Timeframe Trend Alignment
input ENUM_TIMEFRAMES      InpHTFTF               = PERIOD_H4;             // Primary HTF Trend Timeframe
input int                  InpHTFFastEMA          = 20;                    // HTF Fast EMA Period
input int                  InpHTFSlowEMA          = 50;                    // HTF Slow EMA Period
input int                  InpHTFTrendEMA         = 200;                   // HTF Trend EMA Period
input bool                 InpHTFRequire200       = true;                  // HTF: Require Close[1] on Trend Side of 200 EMA
input bool                 InpHTFRequireSlope     = true;                  // HTF: Require Fast EMA Sloping in Trade Direction
input int                  InpHTFADXPeriod        = 14;                    // HTF ADX Period
input double               InpHTFMinADX           = 20.0;                  // HTF: Min ADX Required (0 = Off)
input bool                 InpHTFRequireDI        = true;                  // HTF: Require +DI/-DI Alignment With Trade
input bool                 InpUseMidTFAlign       = false;                 // Enable Intermediate TF Alignment (e.g. H1 for M30)
input ENUM_TIMEFRAMES      InpMidTF               = PERIOD_H1;             // Intermediate Trend Timeframe
input int                  InpMidFastEMA          = 20;                    // Mid-TF Fast EMA Period
input int                  InpMidSlowEMA          = 50;                    // Mid-TF Slow EMA Period
input int                  InpMidADXPeriod        = 14;                    // Mid-TF ADX Period
input double               InpMidMinADX           = 18.0;                  // Mid-TF: Min ADX Required (0 = Off)
input bool                 InpMidRequireDI        = true;                  // Mid-TF: Require +DI/-DI Alignment With Trade
input int                  InpSigADXPeriod        = 14;                    // Signal-TF ADX Period
input double               InpSigMinADX           = 0.0;                   // Signal-TF: Min ADX Required (0 = Off)
input bool                 InpSigRequireDI        = true;                  // Signal-TF: Require +DI/-DI Alignment With Trade

input group "=== 5. Strict TP > SL, Structural SL & Active Management ==="
input bool                 InpUseStructuralSL     = false;                 // Judas/Swing: Anchor SL Beyond Sweep/Swing Extreme
input int                  InpSwingLookback       = 3;                     // Swing Lookback Bars (When Structural SL Enabled)
input double               InpSLBufferATR         = 0.30;                  // Extra Buffer Beyond Sweep/Swing Extreme (x ATR)
input double               InpSLATRMult           = 1.50;                  // Base Stop Loss ATR Multiplier
input double               InpMinSLATR            = 1.10;                  // Minimum Stop Loss Clamp (x ATR)
input double               InpMaxSLATR            = 2.20;                  // Maximum Stop Loss Clamp (x ATR)
input double               InpTPRatio             = 2.20;                  // Strict Reward:Risk Ratio (Must Be > 1.0, e.g. 1.8-2.4)
input bool                 InpUseBreakEven        = true;                  // Enable Break-Even Move (Strictly >= 1.25R)
input double               InpBETriggerR          = 1.35;                  // Break-Even Trigger (+R, Must Be >= 1.25)
input double               InpBELockR             = 0.35;                  // Locked Profit on Break-Even (+R)

input group "=== 6. Position Sizing, Spread & Circuit Breakers ==="
input ENUM_PBRK_LOT_MODE   InpLotMode             = LOT_RISK_PERCENT;      // Position Sizing Mode
input double               InpRiskPercent         = 0.18;                  // Risk Per Trade (% Equity)
input double               InpFixedLots           = 0.01;                  // Fixed Lot Size
input double               InpMaxLotSize          = 3.00;                  // Max Lot Size Per Trade
input double               InpMaxSpreadPips       = 0.0;                   // Max Absolute Spread (Pips, 0 = Off)
input double               InpMaxSpreadToSLPct    = 12.0;                  // Max Spread as % of SL Distance (0 = Off)
input int                  InpCooldownBars        = 3;                     // Min Signal Bars Between Entries Per Symbol
input int                  InpLossCooldownBars    = 6;                     // Extra Cooldown Bars After Symbol Loss
input int                  InpMaxConsecLossesSym  = 2;                     // Pause Symbol for Day After N Consec Losses (0 = Off)
input double               InpMaxDailyLossPct     = 2.00;                  // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong                InpMaxSlippagePoints   = 20;                    // Max Deviation / Slippage (Points)

input group "=== 7. Session, Rollover, News & Safety Guards ==="
input bool                 InpUseSessionFilter    = true;                  // Enable Trading Session Hours (Server/UTC Time)
input int                  InpStartHour           = 7;                     // Session Start Hour (0-23)
input int                  InpEndHour             = 19;                    // Session End Hour (0-23)
input bool                 InpAvoidRollover       = true;                  // Block Entries & Tick BE During Rollover
input int                  InpRolloverStartHour   = 22;                    // Rollover Blackout Start Hour (0-23)
input int                  InpRolloverEndHour     = 1;                     // Rollover Blackout End Hour (0-23)
input bool                 InpAvoidFridayLateEntry= true;                  // Block New Entries Late Friday
input int                  InpFridayCutoffHour    = 17;                    // Friday Cutoff Hour (Server Time)
input bool                 InpUseNewsFilter       = true;                  // Enable Common\Files News Blackout Filter
input int                  InpNewsBufferMins      = 20;                    // News Blackout Half-Window (+/- Minutes)
input bool                 InpAllowLiveTrading    = false;                 // SAFETY: Allow Real/Live Account Trading
input ulong                InpMagicNumber         = 740410;                // EA Magic Number
input string               InpTradeComment        = "PBRK_Portfolio";      // Order Comment
input bool                 InpShowChartHUD        = true;                  // Display Portfolio HUD on Chart
input string               InpTesterEquityFile    = "";                    // Strategy Tester Equity CSV (15m Bucket)

//+------------------------------------------------------------------+
//| Structures                                                       |
//+------------------------------------------------------------------+
struct SPBRKSymSlot
{
   string   symbol;
   string   baseCcy;
   string   quoteCcy;
   double   pipSize;
   int      digits;
   double   point;
   int      hBands;
   int      hATR;
   int      hSigADX;
   int      hKeltnerEMA;
   int      hHTFFast;
   int      hHTFSlow;
   int      hHTFTrend;
   int      hHTFADX;
   int      hMidFast;
   int      hMidSlow;
   int      hMidADX;
   datetime lastBarTime;
   datetime lastEntryBarTime;
   datetime lastLossBarTime;
   datetime closedBackoffUntil;
   datetime lastClosedLogTime;
   double   lastATR;
   // Engine 1: Asian-Box Judas daily state
   int      judasDayKey;
   bool     boxComputed;
   bool     boxValid;
   double   boxHigh;
   double   boxLow;
   bool     sweptHighToday;
   bool     sweptLowToday;
   double   judasHigh;
   double   judasLow;
   bool     tradedToday;
};

struct SPBRKPosRisk
{
   ulong    ticket;
   string   symbol;
   int      dir;            // +1 BUY, -1 SELL
   double   openPrice;
   double   initialSL;
   double   initRiskDist;
   bool     beApplied;
};

struct SPBRKNewsEvent
{
   datetime eventTime;
   string   currency;
   int      importance;
   string   title;
};

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade           g_trade;
SPBRKSymSlot     g_syms[];
int              g_symCount         = 0;
SPBRKPosRisk     g_posRisks[];
SPBRKNewsEvent   g_newsEvents[];
bool             g_newsLoaded       = false;
bool             g_newsWarned       = false;
bool             g_dailyHalted      = false;
datetime         g_lastHudTime      = 0;
int              g_eqCsvHandle      = INVALID_HANDLE;
datetime         g_lastEqBucketTime = 0;
bool             g_timerSet         = false;

//+------------------------------------------------------------------+
//| Helper: Parse Base & Quote Currencies (FX, Gold & Indices Safe)  |
//+------------------------------------------------------------------+
bool IsIndexOrCommodityToken(const string up)
{
   return(StringFind(up, "USTEC") >= 0 || StringFind(up, "NAS")    >= 0 ||
          StringFind(up, "US500") >= 0 || StringFind(up, "SPX")    >= 0 ||
          StringFind(up, "US30")  >= 0 || StringFind(up, "JP225")  >= 0 ||
          StringFind(up, "NIK")   >= 0 || StringFind(up, "DAX")    >= 0 ||
          StringFind(up, "GER")   >= 0 || StringFind(up, "DE30")   >= 0 ||
          StringFind(up, "DE40")  >= 0 || StringFind(up, "UK100")  >= 0 ||
          StringFind(up, "FR40")  >= 0 || StringFind(up, "STOXX")  >= 0 ||
          StringFind(up, "AUS200")>= 0);
}

void ParseSymbolCurrencies(const string sym, string &outBase, string &outQuote)
{
   string up = sym;
   StringToUpper(up);

   // Keep non-FX index CFDs isolated from FX/Gold USD currency caps
   if(IsIndexOrCommodityToken(up))
   {
      outBase  = up + "_B";
      outQuote = up + "_Q";
      return;
   }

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

   if(StringLen(outBase) < 3)  outBase  = up + "_B";
   if(StringLen(outQuote) < 3 || outQuote == outBase) outQuote = up + "_Q";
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
         SPBRKNewsEvent key = g_newsEvents[i];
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

   if(!FileIsExist(PBRK_NEWS_CSV_FILE, FILE_COMMON))
   {
      if(!g_newsWarned)
      {
         g_newsWarned = true;
         PrintFormat("[NEWS INFO] Common\\Files\\%s not found; news blackout inactive.", PBRK_NEWS_CSV_FILE);
      }
      return;
   }

   int fh = FileOpen(PBRK_NEWS_CSV_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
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

bool IsSymbolInNewsBlackout(const SPBRKSymSlot &slot, const datetime nowSrv, string &outReason)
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
      bool match = (ccy == slot.baseCcy || ccy == slot.quoteCcy);
      string up = slot.symbol;
      StringToUpper(up);
      if(!match && ccy == "USD" && IsIndexOrCommodityToken(up))
      {
         if(StringFind(up, "USTEC") >= 0 || StringFind(up, "US500") >= 0 || StringFind(up, "US30") >= 0)
            match = true;
      }
      if(!match && ccy == "JPY" && StringFind(up, "JP225") >= 0)
         match = true;
      if(!match && ccy == "EUR" && (StringFind(up, "DE30") >= 0 || StringFind(up, "DE40") >= 0 ||
                                    StringFind(up, "DAX") >= 0 || StringFind(up, "GER") >= 0 ||
                                    StringFind(up, "FR40") >= 0 || StringFind(up, "STOXX") >= 0))
         match = true;

      if(match)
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
      if(g_syms[i].hBands      != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hBands);      g_syms[i].hBands      = INVALID_HANDLE; }
      if(g_syms[i].hATR        != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hATR);        g_syms[i].hATR        = INVALID_HANDLE; }
      if(g_syms[i].hSigADX     != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hSigADX);     g_syms[i].hSigADX     = INVALID_HANDLE; }
      if(g_syms[i].hKeltnerEMA != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hKeltnerEMA); g_syms[i].hKeltnerEMA = INVALID_HANDLE; }
      if(g_syms[i].hHTFFast    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFFast);    g_syms[i].hHTFFast    = INVALID_HANDLE; }
      if(g_syms[i].hHTFSlow    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFSlow);    g_syms[i].hHTFSlow    = INVALID_HANDLE; }
      if(g_syms[i].hHTFTrend   != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFTrend);   g_syms[i].hHTFTrend   = INVALID_HANDLE; }
      if(g_syms[i].hHTFADX     != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHTFADX);     g_syms[i].hHTFADX     = INVALID_HANDLE; }
      if(g_syms[i].hMidFast    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hMidFast);    g_syms[i].hMidFast    = INVALID_HANDLE; }
      if(g_syms[i].hMidSlow    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hMidSlow);    g_syms[i].hMidSlow    = INVALID_HANDLE; }
      if(g_syms[i].hMidADX     != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hMidADX);     g_syms[i].hMidADX     = INVALID_HANDLE; }
   }
   ArrayResize(g_syms, 0);
   g_symCount = 0;
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   long tradeMode = AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(tradeMode == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveTrading)
   {
      Print("[SAFETY BLOCK] Live account detected while InpAllowLiveTrading=false. ",
            "Validate on Demo first or explicitly set InpAllowLiveTrading=true.");
      return(INIT_FAILED);
   }

   if(InpBBPeriod < 5 || InpBBDeviation <= 0.5 || InpATRPeriod < 2 || InpSqueezeLookback < 1 ||
      InpHTFFastEMA < 2 || InpHTFSlowEMA <= InpHTFFastEMA || InpHTFTrendEMA <= InpHTFSlowEMA ||
      InpHTFADXPeriod < 2 || InpMidFastEMA < 2 || InpMidSlowEMA <= InpMidFastEMA ||
      InpMidADXPeriod < 2 || InpSigADXPeriod < 2 || InpSwingLookback < 1)
   {
      Print("[CONFIG ERROR] Invalid indicator or lookback periods.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxSqueezeWidthATR <= 0.0 || InpKeltnerATRMult <= 0.0 || InpMinBodyATR < 0.0 ||
      InpMinClosePosPct < 0.0 || InpMinClosePosPct > 1.0 || InpMaxBarRangeATR < 0.0)
   {
      Print("[CONFIG ERROR] Invalid squeeze, body, close-position, or range threshold.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpAsianStartHour < 0 || InpAsianStartHour > 23 || InpAsianEndHour < 0 || InpAsianEndHour > 23 ||
      InpAsianStartHour >= InpAsianEndHour || InpJudasCutoffHour < InpAsianEndHour || InpJudasCutoffHour > 23 ||
      InpMinBoxBars < 2 || InpMinBoxATR < 0.0 || InpJudasSweepATR < 0.0)
   {
      Print("[CONFIG ERROR] Invalid Asian-box / Judas window parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSLATRMult <= 0.0 || InpMinSLATR <= 0.0 || InpMaxSLATR < InpMinSLATR || InpSLBufferATR < 0.0)
   {
      Print("[CONFIG ERROR] Invalid SL ATR parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpTPRatio <= 1.0)
   {
      Print("[CONFIG ERROR] Strict TP > SL requires InpTPRatio > 1.0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpUseBreakEven && (InpBETriggerR < 1.25 || InpBELockR < 0.0 || InpBELockR >= InpBETriggerR))
   {
      Print("[CONFIG ERROR] Break-Even requires InpBETriggerR >= 1.25 and 0 <= InpBELockR < InpBETriggerR.");
      return(INIT_PARAMETERS_INCORRECT);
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

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetAsyncMode(false);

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

      int hB  = iBands(sym, InpSignalTF, InpBBPeriod, 0, InpBBDeviation, PRICE_CLOSE);
      int hA  = iATR(sym, InpSignalTF, InpATRPeriod);
      int hSA = iADX(sym, InpSignalTF, InpSigADXPeriod);
      int hKE = InpUseKeltnerSqueeze ? iMA(sym, InpSignalTF, InpBBPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;

      int hHF = InpUseHTFAlign ? iMA(sym, InpHTFTF, InpHTFFastEMA, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hHS = InpUseHTFAlign ? iMA(sym, InpHTFTF, InpHTFSlowEMA, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hHT = (InpUseHTFAlign && InpHTFRequire200) ? iMA(sym, InpHTFTF, InpHTFTrendEMA, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hHA = InpUseHTFAlign ? iADX(sym, InpHTFTF, InpHTFADXPeriod) : INVALID_HANDLE;

      int hMF = InpUseMidTFAlign ? iMA(sym, InpMidTF, InpMidFastEMA, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hMS = InpUseMidTFAlign ? iMA(sym, InpMidTF, InpMidSlowEMA, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hMA = InpUseMidTFAlign ? iADX(sym, InpMidTF, InpMidADXPeriod) : INVALID_HANDLE;

      bool okHandles = (hB != INVALID_HANDLE && hA != INVALID_HANDLE && hSA != INVALID_HANDLE);
      if(InpUseKeltnerSqueeze && hKE == INVALID_HANDLE) okHandles = false;
      if(InpUseHTFAlign && (hHF == INVALID_HANDLE || hHS == INVALID_HANDLE || hHA == INVALID_HANDLE)) okHandles = false;
      if(InpUseHTFAlign && InpHTFRequire200 && hHT == INVALID_HANDLE) okHandles = false;
      if(InpUseMidTFAlign && (hMF == INVALID_HANDLE || hMS == INVALID_HANDLE || hMA == INVALID_HANDLE)) okHandles = false;

      if(!okHandles)
      {
         if(hB  != INVALID_HANDLE) IndicatorRelease(hB);
         if(hA  != INVALID_HANDLE) IndicatorRelease(hA);
         if(hSA != INVALID_HANDLE) IndicatorRelease(hSA);
         if(hKE != INVALID_HANDLE) IndicatorRelease(hKE);
         if(hHF != INVALID_HANDLE) IndicatorRelease(hHF);
         if(hHS != INVALID_HANDLE) IndicatorRelease(hHS);
         if(hHT != INVALID_HANDLE) IndicatorRelease(hHT);
         if(hHA != INVALID_HANDLE) IndicatorRelease(hHA);
         if(hMF != INVALID_HANDLE) IndicatorRelease(hMF);
         if(hMS != INVALID_HANDLE) IndicatorRelease(hMS);
         if(hMA != INVALID_HANDLE) IndicatorRelease(hMA);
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
      g_syms[idx].hBands             = hB;
      g_syms[idx].hATR               = hA;
      g_syms[idx].hSigADX            = hSA;
      g_syms[idx].hKeltnerEMA        = hKE;
      g_syms[idx].hHTFFast           = hHF;
      g_syms[idx].hHTFSlow           = hHS;
      g_syms[idx].hHTFTrend          = hHT;
      g_syms[idx].hHTFADX            = hHA;
      g_syms[idx].hMidFast           = hMF;
      g_syms[idx].hMidSlow           = hMS;
      g_syms[idx].hMidADX            = hMA;
      g_syms[idx].lastBarTime        = iTime(sym, InpSignalTF, 0);
      g_syms[idx].lastEntryBarTime   = 0;
      g_syms[idx].lastLossBarTime    = 0;
      g_syms[idx].closedBackoffUntil = 0;
      g_syms[idx].lastClosedLogTime  = 0;
      g_syms[idx].lastATR            = 0.0;
      g_syms[idx].judasDayKey        = 0;
      g_syms[idx].boxComputed        = false;
      g_syms[idx].boxValid           = false;
      g_syms[idx].boxHigh            = 0.0;
      g_syms[idx].boxLow             = 0.0;
      g_syms[idx].sweptHighToday     = false;
      g_syms[idx].sweptLowToday      = false;
      g_syms[idx].judasHigh          = 0.0;
      g_syms[idx].judasLow           = 0.0;
      g_syms[idx].tradedToday        = false;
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

   g_eqCsvHandle      = INVALID_HANDLE;
   g_lastEqBucketTime = 0;
   g_timerSet         = false;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
      {
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
         g_timerSet = EventSetTimer(60);
      }
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   string symListStr = "";
   for(int i = 0; i < g_symCount; i++)
      symListStr += (i > 0 ? "," : "") + g_syms[i].symbol;

   PrintFormat("[INIT OK] %s v1.00 | Mode=%s | ActiveSymbols(%d)=%s | SigTF=%s HTF=%s | MaxGlobal=%d MaxPerCcy=%d | Risk=%.2f%% TP=%.2fR | Magic=%I64u",
               InpTradeComment, EnumToString(InpEngineMode), g_symCount, symListStr,
               EnumToString(InpSignalTF), EnumToString(InpHTFTF),
               InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent, InpTPRatio, InpMagicNumber);

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "PortfolioBreakout_EA", _Symbol, InpSignalTF,
                       "ACTIVE", InpTradeComment, GetSymbolSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "PortfolioBreakout_EA", _Symbol, InpSignalTF,
                          StringFormat("%s | Mode=%s | Symbols=%d | TP=%.2fR | Risk=%.2f%%",
                                       InpTradeComment, EnumToString(InpEngineMode), g_symCount, InpTPRatio, InpRiskPercent),
                          StringFormat("{\"engine_mode\":\"%s\",\"symbols_count\":%d,\"signal_tf\":\"%s\",\"htf\":\"%s\","
                                       "\"max_global\":%d,\"max_per_ccy\":%d,\"risk_pct\":%.2f,\"tp_ratio\":%.2f}",
                                       EnumToString(InpEngineMode), g_symCount, EnumToString(InpSignalTF), EnumToString(InpHTFTF),
                                       InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent, InpTPRatio));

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

   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "PortfolioBreakout_EA", _Symbol, InpSignalTF,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

void RecordTesterEquityIfNewBucket()
{
   if(g_eqCsvHandle == INVALID_HANDLE) return;
   datetime nowT = TimeCurrent();
   if(nowT <= 0) return;
   datetime bucket = (nowT / 900) * 900;
   if(bucket == 0 || bucket == g_lastEqBucketTime) return;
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
   bool inRollover = IsInRolloverBlackout();

   // 1. Tick-safe Break-Even management (>= 1.25R only)
   if(!inRollover && InpUseBreakEven && InpBETriggerR >= 1.25)
      ManageBreakEvenTicks();

   // 2. Scan each symbol once per closed bar on InpSignalTF
   int minSigBars = MathMax(InpBBPeriod + InpSqueezeLookback + 5, MathMax(InpATRPeriod + 5, InpSigADXPeriod + 5));
   if(InpEngineMode == PBRK_ASIAN_JUDAS_CONT)
      minSigBars = MathMax(minSigBars, 60);
   int minHTFBars = InpUseHTFAlign ? (InpHTFRequire200 ? (InpHTFTrendEMA + 5) : (InpHTFSlowEMA + 5)) : 10;
   int minMidBars = InpUseMidTFAlign ? (InpMidSlowEMA + 5) : 10;

   for(int i = 0; i < g_symCount; i++)
   {
      string sym = g_syms[i].symbol;
      if(Bars(sym, InpSignalTF) < minSigBars)
         continue;
      if(InpUseHTFAlign && Bars(sym, InpHTFTF) < minHTFBars)
         continue;
      if(InpUseMidTFAlign && Bars(sym, InpMidTF) < minMidBars)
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
         ProcessSymbolNewBar(i, barTime, inRollover);
         g_lastHudTime = 0;
      }
   }

   // 3. Optional Chart HUD
   if(InpShowChartHUD && !MQLInfoInteger(MQL_OPTIMIZATION))
   {
      datetime nowLocal = TimeLocal();
      if(nowLocal - g_lastHudTime >= 5)
      {
         g_lastHudTime = nowLocal;
         UpdateChartHUD();
      }
   }

   // 4. Live Dashboard Heartbeat
   if(BotBridge_IsLiveRuntime())
   {
      double chartAtr = (g_symCount > 0) ? g_syms[0].lastATR : 0.0;
      BotBridge_Heartbeat(InpMagicNumber, "PortfolioBreakout_EA", _Symbol, InpSignalTF,
                          (g_dailyHalted ? "HALTED" : (inRollover ? "ROLLOVER" : (IsWithinSessionWindow() ? "ACTIVE" : "OFF_SESSION"))),
                          InpTradeComment, GetSymbolSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), chartAtr);
   }
}

//+------------------------------------------------------------------+
//| Engine 1 Helper: Update Asian Box & Judas Sweep State on Bar [1] |
//+------------------------------------------------------------------+
void UpdateAsianJudasState(const int symIdx, const datetime currentBarTime, const double atr1)
{
   string sym = g_syms[symIdx].symbol;
   MqlDateTime dt;
   TimeToStruct(currentBarTime, dt);
   int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;

   if(dayKey != g_syms[symIdx].judasDayKey)
   {
      g_syms[symIdx].judasDayKey    = dayKey;
      g_syms[symIdx].boxComputed    = false;
      g_syms[symIdx].boxValid       = false;
      g_syms[symIdx].boxHigh        = 0.0;
      g_syms[symIdx].boxLow         = 0.0;
      g_syms[symIdx].sweptHighToday = false;
      g_syms[symIdx].sweptLowToday  = false;
      g_syms[symIdx].judasHigh      = 0.0;
      g_syms[symIdx].judasLow       = 0.0;
      g_syms[symIdx].tradedToday    = false;
   }

   if(dt.hour < InpAsianEndHour)
      return;

   if(!g_syms[symIdx].boxComputed)
   {
      MqlDateTime dayDt = dt;
      dayDt.hour = 0; dayDt.min = 0; dayDt.sec = 0;
      datetime dayStart = StructToTime(dayDt);
      datetime boxStart = dayStart + (datetime)(InpAsianStartHour * 3600);
      datetime boxEnd   = dayStart + (datetime)(InpAsianEndHour   * 3600);

      double bHigh = 0.0, bLow = 0.0;
      int    bCount = 0;
      for(int k = 1; k <= 200; k++)
      {
         datetime bt = iTime(sym, InpSignalTF, k);
         if(bt == 0 || bt < boxStart) break;
         if(bt >= boxStart && bt < boxEnd)
         {
            double h = iHigh(sym, InpSignalTF, k);
            double l = iLow(sym,  InpSignalTF, k);
            if(h > 0.0 && l > 0.0)
            {
               if(bCount == 0) { bHigh = h; bLow = l; }
               else            { bHigh = MathMax(bHigh, h); bLow = MathMin(bLow, l); }
               bCount++;
            }
         }
      }

      g_syms[symIdx].boxComputed = true;
      double boxH = bHigh - bLow;
      if(bCount >= InpMinBoxBars && atr1 > 0.0 && bHigh > bLow &&
         boxH >= InpMinBoxATR * atr1 && (InpMaxBoxATR <= 0.0 || boxH <= InpMaxBoxATR * atr1))
      {
         g_syms[symIdx].boxHigh  = bHigh;
         g_syms[symIdx].boxLow   = bLow;
         g_syms[symIdx].boxValid = true;
      }
   }

   if(!g_syms[symIdx].boxValid)
      return;

   // Update Judas sweep tracking using strictly closed bar [1]
   datetime bar1Time = iTime(sym, InpSignalTF, 1);
   MqlDateTime dt1;
   TimeToStruct(bar1Time, dt1);
   if(dt1.hour < InpAsianEndHour)
      return;

   double high1 = iHigh(sym, InpSignalTF, 1);
   double low1  = iLow(sym,  InpSignalTF, 1);
   double sweepPx = InpJudasSweepATR * atr1;

   if(low1 > 0.0 && low1 <= (g_syms[symIdx].boxLow - sweepPx))
   {
      g_syms[symIdx].sweptLowToday = true;
      g_syms[symIdx].judasLow = (g_syms[symIdx].judasLow <= 0.0) ? low1 : MathMin(g_syms[symIdx].judasLow, low1);
   }
   if(high1 > 0.0 && high1 >= (g_syms[symIdx].boxHigh + sweepPx))
   {
      g_syms[symIdx].sweptHighToday = true;
      g_syms[symIdx].judasHigh = (g_syms[symIdx].judasHigh <= 0.0) ? high1 : MathMax(g_syms[symIdx].judasHigh, high1);
   }
}

//+------------------------------------------------------------------+
//| Per-Symbol Closed-Bar Evaluation                                 |
//+------------------------------------------------------------------+
void ProcessSymbolNewBar(const int symIdx, const datetime currentBarTime, const bool inRollover)
{
   string sym = g_syms[symIdx].symbol;

   // Read ATR early so Asian-box validation & sweep tracking always stay current even while holding a position
   double atr[];
   ArraySetAsSeries(atr, true);
   int atrCopy = MathMax(InpSqueezeLookback + 4, 5);
   if(CopyBuffer(g_syms[symIdx].hATR, 0, 0, atrCopy, atr) < atrCopy)
      return;
   double atr1 = atr[1];
   if(atr1 <= 0.0) return;
   g_syms[symIdx].lastATR = atr1;

   if(InpEngineMode == PBRK_ASIAN_JUDAS_CONT)
      UpdateAsianJudasState(symIdx, currentBarTime, atr1);

   // Max 1 position per symbol
   if(HasSymbolPosition(sym))
      return;

   if(inRollover)
      return;

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      if(IsWithinSessionWindow())
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   if(!IsWithinSessionWindow())
      return;

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return;

   if(InpEngineMode == PBRK_ASIAN_JUDAS_CONT)
   {
      if(!g_syms[symIdx].boxValid || g_syms[symIdx].tradedToday)
         return;
      if(dt.hour < InpAsianEndHour || dt.hour >= InpJudasCutoffHour)
         return;
   }

   // Global concurrency cap
   if(InpMaxGlobalPositions > 0 && CountGlobalPositions() >= InpMaxGlobalPositions)
      return;

   // Cooldown & loss cooldown
   if(InpCooldownBars > 0 && g_syms[symIdx].lastEntryBarTime > 0)
   {
      int barsSince = iBarShift(sym, InpSignalTF, g_syms[symIdx].lastEntryBarTime);
      if(barsSince >= 0 && barsSince < InpCooldownBars)
         return;
   }
   UpdateLastLossBar(symIdx);
   if(InpLossCooldownBars > 0 && g_syms[symIdx].lastLossBarTime > 0)
   {
      int barsSinceLoss = iBarShift(sym, InpSignalTF, g_syms[symIdx].lastLossBarTime);
      if(barsSinceLoss >= 0 && barsSinceLoss < InpLossCooldownBars)
         return;
   }

   // Daily loss & consecutive-loss circuit breakers
   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      BotBridge_LogRiskGuard(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct));
      return;
   }
   g_dailyHalted = false;

   if(InpMaxConsecLossesSym > 0 && GetDailySymbolConsecLosses(sym) >= InpMaxConsecLossesSym)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                  "SYM_CONSEC_LOSS_PAUSE", InpTradeComment);
      return;
   }

   // News Blackout Gate
   string newsReason = "";
   if(IsSymbolInNewsBlackout(g_syms[symIdx], TimeCurrent(), newsReason))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                  "NEWS_BLACKOUT", newsReason);
      return;
   }

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   // 1. Evaluate Higher-Timeframe & Intermediate-Timeframe Directional Bias
   bool allowBuy = true, allowSell = true;
   if(!EvaluateTrendBias(symIdx, allowBuy, allowSell))
      return;

   // 2. Signal-TF ADX & DI filter
   double sigAdx[], sigPlusDI[], sigMinusDI[];
   ArraySetAsSeries(sigAdx,     true);
   ArraySetAsSeries(sigPlusDI,  true);
   ArraySetAsSeries(sigMinusDI, true);
   if(CopyBuffer(g_syms[symIdx].hSigADX, 0, 0, 3, sigAdx)     < 2 ||
      CopyBuffer(g_syms[symIdx].hSigADX, 1, 0, 3, sigPlusDI)  < 2 ||
      CopyBuffer(g_syms[symIdx].hSigADX, 2, 0, 3, sigMinusDI) < 2)
      return;

   if(InpSigMinADX > 0.0 && sigAdx[1] < InpSigMinADX)
      return;
   if(InpSigRequireDI)
   {
      allowBuy  = allowBuy  && (sigPlusDI[1] > sigMinusDI[1]);
      allowSell = allowSell && (sigMinusDI[1] > sigPlusDI[1]);
      if(!allowBuy && !allowSell)
         return;
   }

   // 3. Closed Bar Price Data & Momentum Body/Close/Range Quality
   double open1  = iOpen(sym,  InpSignalTF, 1);
   double high1  = iHigh(sym,  InpSignalTF, 1);
   double low1   = iLow(sym,   InpSignalTF, 1);
   double close1 = iClose(sym, InpSignalTF, 1);
   double low2   = iLow(sym,   InpSignalTF, 2);
   double high2  = iHigh(sym,  InpSignalTF, 2);
   double close2 = iClose(sym, InpSignalTF, 2);
   if(open1 <= 0.0 || close1 <= 0.0 || high1 <= 0.0 || low1 <= 0.0 || close2 <= 0.0)
      return;

   double range1 = high1 - low1;
   if(range1 <= 0.0) return;
   if(InpMaxBarRangeATR > 0.0 && range1 > InpMaxBarRangeATR * atr1)
      return;

   // 4. Evaluate Engine Signal (+1 BUY, -1 SELL, 0 NONE)
   int signal = 0;
   double squeezeRatio = 0.0;
   if(InpEngineMode == PBRK_SQUEEZE_BREAKOUT)
      signal = EvaluateSqueezeBreakout(symIdx, open1, high1, low1, close1, close2, atr, allowBuy, allowSell, squeezeRatio);
   else
      signal = EvaluateJudasContinuation(symIdx, open1, high1, low1, close1, high2, low2, close2, atr1, allowBuy, allowSell);

   if(signal == 0)
      return;

   string sigDir = (signal > 0) ? "BUY" : "SELL";

   // 5. Per-Currency Directional Exposure Cap
   string ccyReason = "";
   if(!CheckCurrencyExposureCap(g_syms[symIdx], signal, ccyReason))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                  "CURRENCY_EXPOSURE_CAP", ccyReason);
      return;
   }

   // 6. Entry Price, Structural/ATR SL, Strict TP > SL, Spread & Lot Sizing
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return;

   double entryPrice = (signal > 0) ? ask : bid;
   double slDist = ComputeBreakoutSLDist(symIdx, signal, entryPrice, atr1);
   if(slDist <= 0.0)
      return;

   double minStop = GetSymbolMinStopDist(sym);
   if(slDist < minStop) slDist = minStop;
   double tpDist = MathMax(minStop, slDist * InpTPRatio);
   if(tpDist <= slDist)
      return;

   double pipSize    = g_syms[symIdx].pipSize;
   double spreadPx   = ask - bid;
   double spreadPips = (pipSize > 0.0) ? (spreadPx / pipSize) : 0.0;

   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                  "SPREAD_TOO_WIDE", StringFormat("%.2fp > %.2fp", spreadPips, InpMaxSpreadPips));
      return;
   }
   if(InpMaxSpreadToSLPct > 0.0 && ((spreadPx / slDist) * 100.0 > InpMaxSpreadToSLPct))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                  "SPREAD_SL_PCT", StringFormat("%.1f%% > %.1f%%", (spreadPx / slDist) * 100.0, InpMaxSpreadToSLPct));
      return;
   }

   double lots = CalculateSymbolLotSize(sym, slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF, "LOT_SIZE_ZERO", sigDir);
      return;
   }

   if(!IsSymbolTradableAndFresh(sym))
      return;
   if(TimeCurrent() < g_syms[symIdx].closedBackoffUntil)
      return;

   ENUM_ORDER_TYPE orderType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double marginReq = 0.0;
   if(!OrderCalcMargin(orderType, sym, lots, entryPrice, marginReq))
      return;
   if(marginReq > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                  "MARGIN_INSUFFICIENT", StringFormat("need=%.2f free=%.2f", marginReq, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
   }

   int digits = g_syms[symIdx].digits;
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
      if(InpEngineMode == PBRK_ASIAN_JUDAS_CONT)
         g_syms[symIdx].tradedToday = true;

      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double actualRiskDist = (sl > 0.0) ? MathAbs(fillP - sl) : slDist;
      RegisterPositionRisk(sym, signal, fillP, sl, actualRiskDist);

      string featJson = StringFormat(
         "{\"engine_mode\":\"%s\",\"sig_adx\":%.2f,\"squeeze_bw_atr\":%.2f,\"tp_sl_ratio\":%.2f}",
         EnumToString(InpEngineMode), sigAdx[1], squeezeRatio, tpDist / slDist);

      PrintFormat("[PORTFOLIO BRK OK] %s %.2f %s @ %.*f | SL=%.*f | TP=%.*f (%.2fR) | SigADX=%.1f Sqz=%.2f",
                  sigDir, lots, sym, digits, fillP, digits, sl, digits, tp, tpDist / slDist,
                  sigAdx[1], squeezeRatio);

      BotBridge_LogTradeOpen(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF, tk,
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
      PrintFormat("[PORTFOLIO BRK FAIL] %s %.2f %s | Retcode=%u (%s)",
                  sigDir, lots, sym, rc, g_trade.ResultRetcodeDescription());
      BotBridge_LogOrderError(InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF, sigDir,
                              rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                              entryPrice, lots, sl, tp, InpTradeComment);
   }
}

//+------------------------------------------------------------------+
//| Evaluate HTF & Intermediate-TF Trend Alignment (Closed Bar [1])  |
//+------------------------------------------------------------------+
bool EvaluateTrendBias(const int symIdx, bool &outBuy, bool &outSell)
{
   outBuy  = true;
   outSell = true;
   string sym = g_syms[symIdx].symbol;

   if(InpUseHTFAlign)
   {
      double hFast[], hSlow[], hTrend[], hAdx[], hPlusDI[], hMinusDI[];
      ArraySetAsSeries(hFast,    true);
      ArraySetAsSeries(hSlow,    true);
      ArraySetAsSeries(hTrend,   true);
      ArraySetAsSeries(hAdx,     true);
      ArraySetAsSeries(hPlusDI,  true);
      ArraySetAsSeries(hMinusDI, true);

      if(CopyBuffer(g_syms[symIdx].hHTFFast, 0, 0, 4, hFast)    < 3 ||
         CopyBuffer(g_syms[symIdx].hHTFSlow, 0, 0, 4, hSlow)    < 3 ||
         CopyBuffer(g_syms[symIdx].hHTFADX,  0, 0, 3, hAdx)     < 2 ||
         CopyBuffer(g_syms[symIdx].hHTFADX,  1, 0, 3, hPlusDI)  < 2 ||
         CopyBuffer(g_syms[symIdx].hHTFADX,  2, 0, 3, hMinusDI) < 2)
         return(false);

      double hClose1 = iClose(sym, InpHTFTF, 1);
      if(hClose1 <= 0.0 || hFast[1] <= 0.0 || hSlow[1] <= 0.0)
         return(false);

      bool adxOk = (InpHTFMinADX <= 0.0) || (hAdx[1] >= InpHTFMinADX);
      bool h200Buy = true, h200Sell = true;
      if(InpHTFRequire200 && g_syms[symIdx].hHTFTrend != INVALID_HANDLE)
      {
         if(CopyBuffer(g_syms[symIdx].hHTFTrend, 0, 0, 3, hTrend) < 2 || hTrend[1] <= 0.0)
            return(false);
         h200Buy  = (hClose1 > hTrend[1]);
         h200Sell = (hClose1 < hTrend[1]);
      }

      bool slopeBuy  = !InpHTFRequireSlope || (hFast[1] > hFast[2]);
      bool slopeSell = !InpHTFRequireSlope || (hFast[1] < hFast[2]);
      bool diBuy     = !InpHTFRequireDI    || (hPlusDI[1] > hMinusDI[1]);
      bool diSell    = !InpHTFRequireDI    || (hMinusDI[1] > hPlusDI[1]);

      outBuy  = adxOk && h200Buy  && slopeBuy  && diBuy  && (hFast[1] > hSlow[1]);
      outSell = adxOk && h200Sell && slopeSell && diSell && (hFast[1] < hSlow[1]);
      if(!outBuy && !outSell)
         return(false);
   }

   if(InpUseMidTFAlign)
   {
      double mFast[], mSlow[], mAdx[], mPlusDI[], mMinusDI[];
      ArraySetAsSeries(mFast,    true);
      ArraySetAsSeries(mSlow,    true);
      ArraySetAsSeries(mAdx,     true);
      ArraySetAsSeries(mPlusDI,  true);
      ArraySetAsSeries(mMinusDI, true);

      if(CopyBuffer(g_syms[symIdx].hMidFast, 0, 0, 3, mFast)    < 2 ||
         CopyBuffer(g_syms[symIdx].hMidSlow, 0, 0, 3, mSlow)    < 2 ||
         CopyBuffer(g_syms[symIdx].hMidADX,  0, 0, 3, mAdx)     < 2 ||
         CopyBuffer(g_syms[symIdx].hMidADX,  1, 0, 3, mPlusDI)  < 2 ||
         CopyBuffer(g_syms[symIdx].hMidADX,  2, 0, 3, mMinusDI) < 2)
         return(false);

      double mClose1 = iClose(sym, InpMidTF, 1);
      if(mClose1 <= 0.0 || mFast[1] <= 0.0 || mSlow[1] <= 0.0)
         return(false);

      bool mAdxOk = (InpMidMinADX <= 0.0) || (mAdx[1] >= InpMidMinADX);
      bool mDiBuy  = !InpMidRequireDI || (mPlusDI[1]  > mMinusDI[1]);
      bool mDiSell = !InpMidRequireDI || (mMinusDI[1] > mPlusDI[1]);

      outBuy  = outBuy  && mAdxOk && mDiBuy  && (mFast[1] > mSlow[1]) && (mClose1 > mSlow[1]);
      outSell = outSell && mAdxOk && mDiSell && (mFast[1] < mSlow[1]) && (mClose1 < mSlow[1]);
      if(!outBuy && !outSell)
         return(false);
   }

   return(outBuy || outSell);
}

//+------------------------------------------------------------------+
//| Engine 0: Bollinger / Keltner Volatility-Squeeze Breakout        |
//+------------------------------------------------------------------+
int EvaluateSqueezeBreakout(const int symIdx, const double open1, const double high1, const double low1,
                            const double close1, const double close2, const double &atr[],
                            const bool allowBuy, const bool allowSell, double &outMinSqueezeRatio)
{
   outMinSqueezeRatio = 0.0;
   int need = InpSqueezeLookback + 3;
   double upper[], lower[], kMid[];
   ArraySetAsSeries(upper, true);
   ArraySetAsSeries(lower, true);
   ArraySetAsSeries(kMid,  true);

   if(CopyBuffer(g_syms[symIdx].hBands, 1, 0, need, upper) < need ||
      CopyBuffer(g_syms[symIdx].hBands, 2, 0, need, lower) < need)
      return(0);

   if(InpUseKeltnerSqueeze)
   {
      if(CopyBuffer(g_syms[symIdx].hKeltnerEMA, 0, 0, need, kMid) < need)
         return(0);
   }

   bool squeezed = false;
   double minRatio = 999.0;
   for(int k = 2; k <= InpSqueezeLookback + 1; k++)
   {
      if(atr[k] <= 0.0 || upper[k] <= lower[k]) continue;
      double bwRatio = (upper[k] - lower[k]) / atr[k];
      if(bwRatio < minRatio) minRatio = bwRatio;

      bool widthOk   = (bwRatio <= InpMaxSqueezeWidthATR);
      bool keltnerOk = true;
      if(InpUseKeltnerSqueeze)
      {
         double kcUpper = kMid[k] + InpKeltnerATRMult * atr[k];
         double kcLower = kMid[k] - InpKeltnerATRMult * atr[k];
         keltnerOk = (upper[k] <= kcUpper && lower[k] >= kcLower);
      }
      if(widthOk && keltnerOk)
         squeezed = true;
   }

   outMinSqueezeRatio = (minRatio < 999.0) ? minRatio : 0.0;
   if(!squeezed)
      return(0);

   double atr1   = atr[1];
   double range1 = high1 - low1;
   double minBodyPx = InpMinBodyATR * atr1;

   // Bullish Squeeze Breakout
   bool freshBuy = !InpRequireFreshBreak || (close2 <= upper[2]);
   bool posBuy   = (InpMinClosePosPct <= 0.0) || (((close1 - low1) / range1) >= InpMinClosePosPct);
   bool bodyBuy  = (InpMinBodyATR <= 0.0)     || ((close1 - open1) >= minBodyPx);
   if(allowBuy && freshBuy && close1 > upper[1] && close1 > open1 && bodyBuy && posBuy)
      return(1);

   // Bearish Squeeze Breakout
   bool freshSell = !InpRequireFreshBreak || (close2 >= lower[2]);
   bool posSell   = (InpMinClosePosPct <= 0.0) || (((high1 - close1) / range1) >= InpMinClosePosPct);
   bool bodySell  = (InpMinBodyATR <= 0.0)     || ((open1 - close1) >= minBodyPx);
   if(allowSell && freshSell && close1 < lower[1] && close1 < open1 && bodySell && posSell)
      return(-1);

   return(0);
}

//+------------------------------------------------------------------+
//| Engine 1: Asian-Box Judas Fakeout -> Continuation                |
//+------------------------------------------------------------------+
int EvaluateJudasContinuation(const int symIdx, const double open1, const double high1, const double low1,
                              const double close1, const double high2, const double low2, const double close2,
                              const double atr1, const bool allowBuy, const bool allowSell)
{
   if(!g_syms[symIdx].boxValid)
      return(0);

   double boxH = g_syms[symIdx].boxHigh;
   double boxL = g_syms[symIdx].boxLow;
   double boxHeight = boxH - boxL;
   if(boxHeight <= 0.0) return(0);

   double range1    = high1 - low1;
   double minBodyPx = InpMinBodyATR * atr1;
   double sweepPx   = InpJudasSweepATR * atr1;

   // Bullish Judas: Asian Low swept (sell-side liquidity taken), Asian High clean (optional), strong bullish reclaim inside/above box
   if(allowBuy && g_syms[symIdx].sweptLowToday &&
      (!InpJudasCleanSideOnly || !g_syms[symIdx].sweptHighToday))
   {
      bool recentSweepOrReclaim = (low1 <= (boxL - sweepPx)) || (close2 <= boxL) || (low2 <= (boxL - sweepPx));
      bool notOverChased        = (InpJudasMaxChaseBox <= 0.0) || (close1 <= (boxH + InpJudasMaxChaseBox * boxHeight));
      bool posBuy               = (InpMinClosePosPct <= 0.0) || (((close1 - low1) / range1) >= InpMinClosePosPct);
      bool bodyBuy              = (InpMinBodyATR <= 0.0)     || ((close1 - open1) >= minBodyPx);
      if(recentSweepOrReclaim && close1 > boxL && close1 > open1 && bodyBuy && posBuy && notOverChased)
         return(1);
   }

   // Bearish Judas: Asian High swept (buy-side liquidity taken), Asian Low clean (optional), strong bearish reclaim inside/below box
   if(allowSell && g_syms[symIdx].sweptHighToday &&
      (!InpJudasCleanSideOnly || !g_syms[symIdx].sweptLowToday))
   {
      bool recentSweepOrReclaim = (high1 >= (boxH + sweepPx)) || (close2 >= boxH) || (high2 >= (boxH + sweepPx));
      bool notOverChased        = (InpJudasMaxChaseBox <= 0.0) || (close1 >= (boxL - InpJudasMaxChaseBox * boxHeight));
      bool posSell              = (InpMinClosePosPct <= 0.0) || (((high1 - close1) / range1) >= InpMinClosePosPct);
      bool bodySell             = (InpMinBodyATR <= 0.0)     || ((open1 - close1) >= minBodyPx);
      if(recentSweepOrReclaim && close1 < boxH && close1 < open1 && bodySell && posSell && notOverChased)
         return(-1);
   }

   return(0);
}

//+------------------------------------------------------------------+
//| Structural or ATR Stop Loss Distance                             |
//+------------------------------------------------------------------+
double ComputeBreakoutSLDist(const int symIdx, const int signal, const double entryPrice, const double atr1)
{
   double rawSL = InpSLATRMult * atr1;
   string sym = g_syms[symIdx].symbol;

   if(InpUseStructuralSL)
   {
      double swingDist = 0.0;
      double buf = InpSLBufferATR * atr1;
      if(InpEngineMode == PBRK_ASIAN_JUDAS_CONT)
      {
         if(signal > 0 && g_syms[symIdx].judasLow > 0.0)
            swingDist = entryPrice - (g_syms[symIdx].judasLow - buf);
         else if(signal < 0 && g_syms[symIdx].judasHigh > 0.0)
            swingDist = (g_syms[symIdx].judasHigh + buf) - entryPrice;
      }
      else
      {
         int lb = MathMax(1, InpSwingLookback);
         if(signal > 0)
         {
            int idx = iLowest(sym, InpSignalTF, MODE_LOW, lb, 1);
            if(idx >= 1)
            {
               double swLow = iLow(sym, InpSignalTF, idx);
               if(swLow > 0.0) swingDist = entryPrice - (swLow - buf);
            }
         }
         else
         {
            int idx = iHighest(sym, InpSignalTF, MODE_HIGH, lb, 1);
            if(idx >= 1)
            {
               double swHigh = iHigh(sym, InpSignalTF, idx);
               if(swHigh > 0.0) swingDist = (swHigh + buf) - entryPrice;
            }
         }
      }
      if(swingDist > 0.0)
         rawSL = MathMax(rawSL, swingDist);
   }

   double minSL = MathMax(InpMinSLATR * atr1, GetSymbolMinStopDist(sym));
   double maxSL = MathMax(minSL, InpMaxSLATR * atr1);
   if(rawSL < minSL) rawSL = minSL;
   if(rawSL > maxSL) rawSL = maxSL;
   return(rawSL);
}

//+------------------------------------------------------------------+
//| Per-Currency Net Directional Exposure Cap                        |
//+------------------------------------------------------------------+
bool CheckCurrencyExposureCap(const SPBRKSymSlot &candSlot, const int candDir, string &outReason)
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

      if(pBase  == candSlot.baseCcy)  baseNet  += pDir;
      if(pQuote == candSlot.baseCcy)  baseNet  -= pDir;
      if(pBase  == candSlot.quoteCcy) quoteNet += pDir;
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
//| Position Risk Registry (Preserves Initial 1R Distance for BE)    |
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
//| Tick-Safe Break-Even Management Using Initial 1R (>= 1.25R)      |
//+------------------------------------------------------------------+
void ManageBreakEvenTicks()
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
      if(g_posRisks[rIdx].beApplied) continue;

      double riskDist = g_posRisks[rIdx].initRiskDist;
      if(riskDist <= 0.0) continue;

      int    dir   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double openP = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);

      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0) continue;

      int    digits  = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double pt      = SymbolInfoDouble(sym, SYMBOL_POINT);
      double minStop = GetSymbolMinStopDist(sym);
      double freeze  = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL) * pt;

      if(dir > 0)
      {
         double favMove = bid - openP;
         if(favMove >= InpBETriggerR * riskDist)
         {
            double newSL = NormalizeDouble(openP + InpBELockR * riskDist, digits);
            if(newSL > curSL + pt && (bid - newSL) >= minStop && (curSL == 0.0 || MathAbs(bid - curSL) > freeze))
            {
               if(g_trade.PositionModify(tk, newSL, curTP))
               {
                  g_posRisks[rIdx].beApplied = true;
                  BotBridge_LogTradeManage("TRADE_BE_MOVED", InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                           tk, "BUY", StringFormat("BE Lock %.*f -> %.*f", digits, curSL, digits, newSL));
               }
               else
               {
                  uint rc = g_trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                     HandleMarketClosedRetcode(sIdx, "BE_MODIFY", rc, g_trade.ResultRetcodeDescription());
               }
            }
         }
      }
      else
      {
         double favMove = openP - ask;
         if(favMove >= InpBETriggerR * riskDist)
         {
            double newSL = NormalizeDouble(openP - InpBELockR * riskDist, digits);
            if((curSL == 0.0 || newSL < curSL - pt) && (newSL - ask) >= minStop && (curSL == 0.0 || MathAbs(curSL - ask) > freeze))
            {
               if(g_trade.PositionModify(tk, newSL, curTP))
               {
                  g_posRisks[rIdx].beApplied = true;
                  BotBridge_LogTradeManage("TRADE_BE_MOVED", InpMagicNumber, "PortfolioBreakout_EA", sym, InpSignalTF,
                                           tk, "SELL", StringFormat("BE Lock %.*f -> %.*f", digits, curSL, digits, newSL));
               }
               else
               {
                  uint rc = g_trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                     HandleMarketClosedRetcode(sIdx, "BE_MODIFY", rc, g_trade.ResultRetcodeDescription());
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Position Sizing, Accounting, Tradability & Session Helpers       |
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
      if(PositionGetString(POSITION_SYMBOL) == sym) return(true);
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
   datetime lastQuoteTime = (datetime)SymbolInfoInteger(sym, SYMBOL_TIME);
   if(lastQuoteTime > 0 && (TimeCurrent() - lastQuoteTime) > 300)
      return(false);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return(false);
   return(true);
}

void HandleMarketClosedRetcode(const int symIdx, const string opName, const uint rc, const string rcDesc)
{
   datetime nowSrv = TimeCurrent();
   if(symIdx >= 0 && symIdx < g_symCount)
   {
      g_syms[symIdx].closedBackoffUntil = nowSrv + 300;
      if((nowSrv - g_syms[symIdx].lastClosedLogTime) >= 3600)
      {
         g_syms[symIdx].lastClosedLogTime = nowSrv;
         PrintFormat("[PORTFOLIO BRK SKIP] %s %s paused 5m | rc=%u (%s)",
                     g_syms[symIdx].symbol, opName, rc, rcDesc);
      }
   }
}

double CalculateSymbolLotSize(const string sym, const double slDistPrice)
{
   double volMin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0) return(0.0);

   double rawLots = InpFixedLots;
   if(InpLotMode == LOT_RISK_PERCENT)
   {
      if(slDistPrice <= 0.0) return(0.0);
      double tickSize  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0) return(0.0);

      double riskMoney   = AccountInfoDouble(ACCOUNT_EQUITY) * (InpRiskPercent / 100.0);
      double moneyPerLot = (slDistPrice / tickSize) * tickValue;
      if(moneyPerLot <= 0.0) return(0.0);
      rawLots = riskMoney / moneyPerLot;
   }

   if(InpLotMode == LOT_RISK_PERCENT && rawLots < volMin)
      return(0.0);

   double cappedMax = MathMin(volMax, InpMaxLotSize);
   double stepped   = MathFloor(rawLots / volStep + 1e-9) * volStep;
   if(stepped < volMin)
   {
      if(InpLotMode == LOT_FIXED) stepped = volMin;
      else return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep + 1e-9) * volStep;
   if(stepped < volMin)
      return(0.0);

   return(NormalizeDouble(stepped, GetVolumeDigits(volStep)));
}

int GetVolumeDigits(const double step)
{
   int digits = 0;
   double v = step;
   while(digits < 8 && MathAbs(v - MathRound(v)) > 1e-8)
   {
      v *= 10.0;
      digits++;
   }
   return(digits);
}

void UpdateLastLossBar(const int symIdx)
{
   string sym = g_syms[symIdx].symbol;
   datetime nowSrv = TimeCurrent();
   datetime fromT  = nowSrv - (datetime)(7 * 86400);
   if(!HistorySelect(fromT, nowSrv + 60)) return;

   int deals = HistoryDealsTotal();
   for(int i = deals - 1; i >= 0; i--)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != sym) continue;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(d, DEAL_PROFIT)
                    + HistoryDealGetDouble(d, DEAL_SWAP)
                    + HistoryDealGetDouble(d, DEAL_COMMISSION)
                    + HistoryDealGetDouble(d, DEAL_FEE);
         if(net < 0.0)
         {
            datetime dealT = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
            if(dealT > g_syms[symIdx].lastLossBarTime)
               g_syms[symIdx].lastLossBarTime = dealT;
         }
         break;
      }
   }
}

int GetDailySymbolConsecLosses(const string sym)
{
   int consec = 0;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime dayStart = StructToTime(dt);

   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return(0);

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != sym) continue;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(d, DEAL_PROFIT)
                    + HistoryDealGetDouble(d, DEAL_SWAP)
                    + HistoryDealGetDouble(d, DEAL_COMMISSION)
                    + HistoryDealGetDouble(d, DEAL_FEE);
         if(net < 0.0) consec++;
         else if(net > 0.0) consec = 0;
      }
   }
   return(consec);
}

bool IsDailyLossLimitHit(double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(InpMaxDailyLossPct <= 0.0) return(false);

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime dayStart = StructToTime(dt);

   double realizedToday = 0.0;
   if(HistorySelect(dayStart, TimeCurrent() + 60))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
         long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
         {
            realizedToday += HistoryDealGetDouble(d, DEAL_PROFIT)
                           + HistoryDealGetDouble(d, DEAL_SWAP)
                           + HistoryDealGetDouble(d, DEAL_COMMISSION)
                           + HistoryDealGetDouble(d, DEAL_FEE);
         }
      }
   }

   double floatingMagic = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      floatingMagic += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double dayStartBal = balance - realizedToday;
   if(dayStartBal <= 0.0) return(false);

   outDailyPnLPct = ((realizedToday + floatingMagic) / dayStartBal) * 100.0;
   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

bool IsWithinSessionWindow()
{
   if(!InpUseSessionFilter)
      return(true);
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpStartHour <= InpEndHour)
      return(dt.hour >= InpStartHour && dt.hour < InpEndHour);
   return(dt.hour >= InpStartHour || dt.hour < InpEndHour);
}

bool IsInRolloverBlackout()
{
   if(!InpAvoidRollover)
      return(false);
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpRolloverStartHour <= InpRolloverEndHour)
      return(dt.hour >= InpRolloverStartHour && dt.hour < InpRolloverEndHour);
   return(dt.hour >= InpRolloverStartHour || dt.hour < InpRolloverEndHour);
}

double GetSymbolSpreadPips(const string sym, const double pipSize)
{
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || pipSize <= 0.0) return(0.0);
   return((ask - bid) / pipSize);
}

double GetSymbolMinStopDist(const string sym)
{
   double pt        = SymbolInfoDouble(sym, SYMBOL_POINT);
   long   stopLevel = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   return((double)(stopLevel + 2) * pt);
}

//+------------------------------------------------------------------+
//| On-Chart Portfolio Status HUD                                    |
//+------------------------------------------------------------------+
void UpdateChartHUD()
{
   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);

   string stateTag = BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]"
                     : (g_dailyHalted ? "[HALTED]"
                        : (IsInRolloverBlackout() ? "[ROLLOVER]"
                           : (IsWithinSessionWindow() ? "[ACTIVE]" : "[OFF-SESSION]")));
   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";

   string symSummary = "";
   for(int i = 0; i < g_symCount; i++)
   {
      bool hasP = HasSymbolPosition(g_syms[i].symbol);
      symSummary += (i > 0 ? " " : "") + g_syms[i].symbol + (hasP ? "*" : "");
   }

   string hud = StringFormat(
      "%s v1.00 [%s] | %s | %s -> HTF %s | Magic=%I64u %s\n"
      "Symbols(%d): %s\n"
      "Open: %d/%d | MaxPerCcy: %d | Risk: %.2f%% | TP: %.2fR | BE: %s\n"
      "Daily P&L: %.2f%% | NewsFilter: %s (%dm)",
      InpTradeComment, accType, EnumToString(InpEngineMode), EnumToString(InpSignalTF), EnumToString(InpHTFTF),
      InpMagicNumber, stateTag,
      g_symCount, symSummary,
      CountGlobalPositions(), InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent, InpTPRatio,
      (InpUseBreakEven ? StringFormat("%.2fR (+%.2fR)", InpBETriggerR, InpBELockR) : "OFF"),
      dailyPnLPct, (InpUseNewsFilter ? (g_newsLoaded ? "ON" : "NO_CSV") : "OFF"), InpNewsBufferMins
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
