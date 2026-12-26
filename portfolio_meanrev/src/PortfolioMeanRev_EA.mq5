//+------------------------------------------------------------------+
//|                                          PortfolioMeanRev_EA.mq5 |
//|     Native Multi-Symbol High-Winrate Mean-Reversion Portfolio EA |
//|   - Single-chart multi-symbol scanner (shared equity & caps)     |
//|   - Closed-bar BB/RSI/Pullback/Turtle-Soup Sweep + Macro Align   |
//|   - Low/non-rising H1 & LTF ADX regime + news & rollover guards  |
//|   - True position-level WR exit: Fixed/MidCap TP, BE, RSI-Revert |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.30"
#property description "Native Multi-Symbol Portfolio EA (Mean-Reversion, Trend EMA Pullback & Sweep-in-Trend)."
#property description "Enforces per-symbol, per-currency directional, and global exposure caps,"
#property description "closed-bar signals, and demo-first live trading safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

#define PMR_NEWS_CSV_FILE "mt5_high_impact_news.csv"

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_PMR_TP_MODE
{
   TP_FIXED_RR    = 0, // Fixed R:R Multiple of Initial SL
   TP_MIDBAND_CAP = 1  // Min(Mid-Band Distance, Max R:R), Bounded Below by Min R:R
};

enum ENUM_PMR_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   LOT_FIXED        = 1  // Fixed Lot Size
};

enum ENUM_PMR_TREND_ALIGN
{
   TREND_ALIGN_OFF                = 0, // Off (Mean-Reversion Both Directions)
   TREND_ALIGN_WITH_MACRO         = 1, // Macro-Trend Aligned Pullbacks Only
   TREND_ALIGN_NO_EXTREME_COUNTER = 2  // Block Extreme Counter-Macro Trades Only
};

enum ENUM_PMR_ENTRY_MODE
{
   ENTRY_BB_AND_RSI          = 0, // Classic: BB Outer Pierce AND RSI Extreme
   ENTRY_RSI_OR_BB_PULLBACK  = 1, // Pullback: (RSI Extreme & Mid Touch) OR (BB Pierce & Relaxed RSI)
   ENTRY_SWEEP_RECLAIM       = 2, // Turtle Soup: Prior Swing Sweep + Closed-Bar Reclaim
   ENTRY_SWEEP_OR_BB_RECLAIM = 3, // Hybrid: Classic BB/RSI OR Turtle-Soup Sweep Reclaim
   ENTRY_TREND_EMA_PULLBACK  = 4, // Trend Pullback: Signal EMA Stack + Pullback Zone + Rejection Close
   ENTRY_SWEEP_IN_TREND      = 5  // Trend Sweep: Sweep of Prior Swing + Reclaim Close + Trend Stack
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Multi-Symbol Universe & Portfolio Caps ==="
input string             InpSymbolsCSV           = "EURUSDm,GBPUSDm,USDCHFm,EURGBPm,AUDUSDm,USDCADm,NZDUSDm,USDJPYm"; // Scanned Symbols CSV
input ENUM_TIMEFRAMES    InpSignalTF             = PERIOD_M15;              // Signal & Trade Management Timeframe
input ENUM_TIMEFRAMES    InpTrendTF              = PERIOD_H1;               // Higher-Timeframe Regime & EMA Timeframe
input int                InpMaxGlobalPositions   = 3;                       // Max Simultaneous Open Positions (This Magic)
input int                InpMaxPerCurrency       = 1;                       // Max Net Same-Direction Exposure Per Currency

input group "=== 2. Mean-Reversion Stretch & Exhaustion Signal ==="
input ENUM_PMR_ENTRY_MODE InpEntryMode           = ENTRY_BB_AND_RSI;        // Entry Trigger Mode
input int                InpBBPeriod             = 20;                      // Bollinger Bands Period
input double             InpBBDeviation          = 2.0;                     // Bollinger Bands StdDev Multiplier
input ENUM_APPLIED_PRICE InpAppliedPrice         = PRICE_CLOSE;             // Applied Price for BB & RSI
input int                InpRSIPeriod            = 14;                      // RSI Period
input double             InpRSIOversold          = 30.0;                    // Buy Oversold RSI Threshold (<=)
input double             InpRSIOverbought        = 70.0;                    // Sell Overbought RSI Threshold (>=)
input int                InpTrendEMAPeriod       = 50;                      // HTF Trend EMA Period (on InpTrendTF)
input double             InpMinEMAStretchATR     = 0.50;                    // Min Distance From HTF EMA (x Signal ATR, 0=Off)
input bool               InpRequireReclaimClose  = true;                    // Require Bar[1] Reversal Close Back Inside BB
input bool               InpRequireRSIHook       = true;                    // Require RSI[1] Hook Toward Mean (vs RSI[2])
input bool               InpUseConsecutiveStretch= false;                   // Require Both Bar[2] & Bar[1] Stretched in Zone
input double             InpMaxSignalBarATR      = 2.20;                    // Max Bar[1] High-Low Range (x ATR, 0=Off)
input double             InpMaxCandleBodyATR     = 1.80;                    // Max Bar[1] Candle Body (x ATR, 0=Off)
input double             InpMinClosePosPct       = 0.0;                     // Min Rejection Close Position in Bar[1] Range (0=Off)
input int                InpSweepLookback        = 16;                      // Prior Swing Lookback Bars for Sweep Reclaim
input double             InpMinSweepATR          = 0.05;                    // Min Sweep Pierce Beyond Prior Swing (x ATR)
input int                InpSigFastEMAPeriod     = 20;                      // Signal-TF Fast EMA Period (Trend Pullback)
input int                InpSigSlowEMAPeriod     = 50;                      // Signal-TF Slow EMA Period (Trend Pullback)
input int                InpSigTrendEMAPeriod    = 200;                     // Signal-TF 200 EMA Trend Filter Period
input bool               InpRequireSigEMAAlign   = false;                   // Require Signal-TF Fast > Slow EMA (+ Slope)
input bool               InpRequireSig200Align   = false;                   // Require Signal-TF Slow > 200 EMA & Price Side
input double             InpMinCandleBodyATR     = 0.0;                     // Min Directional Bar[1] Body (x ATR, 0=Off)
input double             InpPullbackZoneATR      = 0.25;                    // Trend Pullback: Max Distance Above/Below Fast EMA (x ATR)

input group "=== 3. Regime Gate (Macro Trend + H1/LTF ADX & Bandwidth) ==="
input ENUM_PMR_TREND_ALIGN InpTrendAlignMode     = TREND_ALIGN_OFF;         // Macro Trend Alignment Mode
input ENUM_TIMEFRAMES    InpMacroTF              = PERIOD_H4;               // Macro Trend Timeframe
input int                InpMacroFastEMA         = 20;                      // Macro Fast EMA Period (on InpMacroTF)
input int                InpMacroSlowEMA         = 100;                     // Macro Slow EMA Period (on InpMacroTF)
input double             InpMacroMinADX          = 0.0;                     // Min Macro ADX for TREND_ALIGN_WITH_MACRO (0=Off)
input double             InpMacroBlockADX        = 24.0;                    // Min Macro ADX to Block Counter-Trend (0=Always Block)
input bool               InpMacroRequireSlope    = false;                   // Require Macro Fast EMA Slope in Trade Direction
input bool               InpMacroRequireDI       = false;                   // Require Macro +DI/-DI Alignment With Trade
input bool               InpUseD1Align           = false;                   // Require Closed-Bar D1 EMA(50) Alignment & Slope
input int                InpADXPeriod            = 14;                      // Signal Timeframe ADX Period
input int                InpH1ADXPeriod          = 14;                      // Trend Timeframe (H1) ADX Period
input double             InpMinH1ADX             = 0.0;                     // Min HTF (InpTrendTF) ADX Allowed (0=Off)
input double             InpMaxH1ADX             = 25.0;                    // Max HTF ADX Allowed (0=Off)
input bool               InpBlockRisingH1ADX     = true;                    // Enforce Non-Rising HTF ADX
input double             InpMaxH1ADXRise         = 2.0;                     // Max Allowed HTF ADX Rise (adx[1]-adx[2])
input bool               InpHtfRequireDI         = false;                   // Require HTF +DI/-DI Alignment With Trade
input bool               InpHtfRequirePriceSide  = false;                   // Require HTF Close on Trend Side of InpTrendEMAPeriod
input double             InpMinLTFADX            = 0.0;                     // Min Signal-TF ADX Allowed (0=Off)
input double             InpMaxLTFADX            = 28.0;                    // Max Signal-TF ADX Allowed (0=Off)
input bool               InpLtfRequireDI         = false;                   // Require Signal-TF +DI/-DI Alignment With Trade
input double             InpMinBBWidthATR        = 1.50;                    // Min Bollinger Width (x ATR, Skip Dead Squeeze)
input double             InpMaxBBWidthATR        = 6.00;                    // Max Bollinger Width (x ATR, Skip Blowout)

input group "=== 4. High-WR Structural SL, TP & Active Management ==="
input int                InpATRPeriod            = 14;                      // ATR Period (Signal TF)
input int                InpSwingLookback        = 3;                       // Swing Extreme Lookback Bars (Closed Bars)
input double             InpSwingBufferATR       = 0.30;                    // Extra Swing SL Buffer (x ATR)
input double             InpSLATRMult            = 2.00;                    // Base SL ATR Multiplier
input double             InpMinSLATR             = 1.50;                    // Minimum SL Clamp (x ATR)
input double             InpMaxSLATR             = 3.20;                    // Maximum SL Clamp (x ATR)
input ENUM_PMR_TP_MODE   InpTPMode               = TP_FIXED_RR;             // Take Profit Mode (No Partial TP)
input double             InpTPtoSLRatio          = 0.75;                    // Target TP : SL Ratio (or Max Cap in MidBand Mode)
input double             InpMinTPtoSLRatio       = 0.55;                    // Minimum Allowed TP : SL Ratio
input double             InpBETriggerR           = 0.50;                    // Move SL to BE at +R (0=Off)
input double             InpBELockR              = 0.10;                    // Locked Profit on BE Move (+R)
input int                InpMaxHoldBars          = 16;                      // Time-Stop: Close Trade After N Signal Bars (0=Off)
input bool               InpExitOnADXSpike       = true;                    // Close Losing Position on Signal-TF ADX Spike
input double             InpExitADXThreshold     = 32.0;                    // ADX Spike Exit Threshold
input bool               InpUseRSIRevertExit     = false;                   // Close 100% in Profit When RSI Reverts to Mean
input double             InpRSIRevertBuyExit     = 60.0;                    // Buy RSI Revert Exit Threshold (>=)
input double             InpRSIRevertSellExit    = 40.0;                    // Sell RSI Revert Exit Threshold (<=)
input double             InpMinRevertProfitR     = 0.35;                    // Min Profit Distance (x Initial 1R) for RSI Revert Exit

input group "=== 5. Position Sizing, Spread & Circuit Breakers ==="
input ENUM_PMR_LOT_MODE  InpLotMode              = LOT_RISK_PERCENT;        // Position Sizing Mode
input double             InpRiskPercent          = 0.30;                    // Risk Per Trade (% Equity)
input double             InpFixedLots            = 0.01;                    // Fixed Lot Size
input double             InpMaxLotSize           = 3.00;                    // Max Lot Size Per Trade
input double             InpMaxSpreadPips        = 2.00;                    // Max Absolute Spread (Pips, 0=Off)
input double             InpMaxSpreadToSLPct     = 15.0;                    // Max Spread as % of SL Distance (0=Off)
input double             InpMaxSpreadToTPPct     = 18.0;                    // Max Spread as % of TP Distance (0=Off)
input double             InpMaxDailyLossPct      = 2.00;                    // Daily Loss Circuit Breaker (% Equity, 0=Off)
input int                InpCooldownBars         = 3;                       // Min Signal Bars Between Entries Per Symbol
input int                InpLossCooldownBars     = 6;                       // Extra Cooldown Bars After Symbol Loss
input int                InpMaxConsecLossesSym   = 2;                       // Pause Symbol for Day After N Consec Losses (0=Off)
input int                InpMaxConsecLossesGlobal= 4;                       // Pause All Trading for Day After N Global Losses (0=Off)

input group "=== 6. Session, Rollover, News & Safety Guards ==="
input bool               InpUseSessionFilter     = true;                    // Enable Trading Session Hours (Server Time)
input int                InpStartHour            = 1;                       // Session Start Hour (0-23, supports wrap)
input int                InpEndHour              = 21;                      // Session End Hour (0-23)
input bool               InpAvoidRollover        = true;                    // Block Entries & Tick BE During Rollover
input int                InpRolloverStartHour    = 22;                      // Rollover Blackout Start Hour (0-23)
input int                InpRolloverEndHour      = 1;                       // Rollover Blackout End Hour (0-23)
input bool               InpAvoidFridayLateEntry = true;                    // Block New Entries Late Friday
input int                InpFridayCutoffHour     = 17;                      // Friday Cutoff Hour (Server Time)
input bool               InpUseNewsFilter        = true;                    // Enable Common\Files News Blackout Filter
input int                InpNewsBufferMins       = 20;                      // News Blackout Half-Window (+/- Minutes)
input ulong              InpMaxSlippagePoints    = 15;                      // Max Order Slippage (Points)
input bool               InpAllowLiveTrading     = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber          = 740400;                  // EA Magic Number
input string             InpTradeComment         = "PortfolioMR";           // Order Comment
input bool               InpShowChartHUD         = true;                    // Display Portfolio HUD on Chart
input string             InpTesterEquityFile     = "";                      // Strategy Tester Equity CSV Filename (Empty=Off)

//+------------------------------------------------------------------+
//| Structures                                                       |
//+------------------------------------------------------------------+
struct SSymSlot
{
   string   symbol;
   string   baseCcy;
   string   quoteCcy;
   double   pipSize;
   int      digits;
   double   point;
   int      hBands;
   int      hRSI;
   int      hATR;
   int      hLtfADX;
   int      hHtfADX;
   int      hHtfEMA;
   int      hMacroFastEMA;
   int      hMacroSlowEMA;
   int      hMacroADX;
   int      hSigFastEMA;
   int      hSigSlowEMA;
   int      hSigTrendEMA;
   int      hD1EMA;
   datetime lastBarTime;
   datetime lastEntryBarTime;
   datetime lastLossBarTime;
   datetime closedBackoffUntil;
   datetime lastClosedLogTime;
   double   lastATR;
};

struct SPosRiskState
{
   ulong    ticket;
   string   symbol;
   int      dir;            // +1 BUY, -1 SELL
   double   openPrice;
   double   initialSL;
   double   initRiskDist;
   bool     beApplied;
};

struct SNewsEvent
{
   datetime eventTime;
   string   currency;
   int      importance;
   string   title;
};

//+------------------------------------------------------------------+
//| Global Variables                                                 |
//+------------------------------------------------------------------+
CTrade        g_trade;
SSymSlot      g_syms[];
int           g_symCount = 0;
SPosRiskState g_posRisks[];
SNewsEvent    g_newsEvents[];
bool          g_newsLoaded       = false;
bool          g_newsWarned       = false;
bool          g_dailyHalted      = false;
datetime      g_lastHudTime      = 0;
int           g_eqCsvHandle      = INVALID_HANDLE;
datetime      g_lastEqBucketTime = 0;
bool          g_timerSet         = false;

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
         SNewsEvent key = g_newsEvents[i];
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

   if(!FileIsExist(PMR_NEWS_CSV_FILE, FILE_COMMON))
   {
      if(!g_newsWarned)
      {
         g_newsWarned = true;
         PrintFormat("[NEWS INFO] Common\\Files\\%s not found; news blackout inactive.", PMR_NEWS_CSV_FILE);
      }
      return;
   }

   int fh = FileOpen(PMR_NEWS_CSV_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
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
      if(imp < 3) continue; // High-impact only

      string titleUp = cols[3];
      StringToUpper(titleUp);
      // Skip non-FX clutter (auctions, energy inventories, routine speeches)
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

bool IsSymbolInNewsBlackout(const SSymSlot &slot, const datetime nowSrv, string &outReason)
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
      if(g_syms[i].hBands  != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hBands);  g_syms[i].hBands  = INVALID_HANDLE; }
      if(g_syms[i].hRSI    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hRSI);    g_syms[i].hRSI    = INVALID_HANDLE; }
      if(g_syms[i].hATR    != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hATR);    g_syms[i].hATR    = INVALID_HANDLE; }
      if(g_syms[i].hLtfADX != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hLtfADX); g_syms[i].hLtfADX = INVALID_HANDLE; }
      if(g_syms[i].hHtfADX != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHtfADX); g_syms[i].hHtfADX = INVALID_HANDLE; }
      if(g_syms[i].hHtfEMA != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hHtfEMA); g_syms[i].hHtfEMA = INVALID_HANDLE; }
      if(g_syms[i].hMacroFastEMA != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hMacroFastEMA); g_syms[i].hMacroFastEMA = INVALID_HANDLE; }
      if(g_syms[i].hMacroSlowEMA != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hMacroSlowEMA); g_syms[i].hMacroSlowEMA = INVALID_HANDLE; }
      if(g_syms[i].hMacroADX     != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hMacroADX);     g_syms[i].hMacroADX     = INVALID_HANDLE; }
      if(g_syms[i].hSigFastEMA   != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hSigFastEMA);   g_syms[i].hSigFastEMA   = INVALID_HANDLE; }
      if(g_syms[i].hSigSlowEMA   != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hSigSlowEMA);   g_syms[i].hSigSlowEMA   = INVALID_HANDLE; }
      if(g_syms[i].hSigTrendEMA  != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hSigTrendEMA);  g_syms[i].hSigTrendEMA  = INVALID_HANDLE; }
      if(g_syms[i].hD1EMA        != INVALID_HANDLE) { IndicatorRelease(g_syms[i].hD1EMA);        g_syms[i].hD1EMA        = INVALID_HANDLE; }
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

   if(InpBBPeriod < 5 || InpBBDeviation <= 0.5 || InpRSIPeriod < 2 ||
      InpADXPeriod < 2 || InpH1ADXPeriod < 2 || InpATRPeriod < 2 || InpTrendEMAPeriod < 5 ||
      InpMacroFastEMA < 2 || InpMacroSlowEMA < 2 || InpSweepLookback < 2 ||
      InpSigFastEMAPeriod < 2 || InpSigSlowEMAPeriod <= InpSigFastEMAPeriod || InpSigTrendEMAPeriod <= InpSigSlowEMAPeriod)
   {
      Print("[CONFIG ERROR] Invalid indicator or lookback period.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMacroMinADX < 0.0 || InpMacroBlockADX < 0.0 || InpMinRevertProfitR < 0.0 ||
      InpMinSweepATR < 0.0 || InpMinClosePosPct < 0.0 || InpMinClosePosPct > 1.0 ||
      InpMinH1ADX < 0.0 || InpMinLTFADX < 0.0 || InpMinCandleBodyATR < 0.0 || InpPullbackZoneATR < 0.0)
   {
      Print("[CONFIG ERROR] Invalid ADX, sweep, close-pos, body, pullback, or revert-profit threshold.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpRSIRevertBuyExit <= 0.0 || InpRSIRevertBuyExit > 100.0 ||
      InpRSIRevertSellExit < 0.0 || InpRSIRevertSellExit >= 100.0)
   {
      Print("[CONFIG ERROR] Invalid RSI revert exit thresholds.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpRSIOversold <= 0.0 || InpRSIOversold >= 50.0 || InpRSIOverbought <= 50.0 || InpRSIOverbought >= 100.0)
   {
      Print("[CONFIG ERROR] Require 0 < InpRSIOversold < 50 < InpRSIOverbought < 100.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMinSLATR <= 0.0 || InpMaxSLATR < InpMinSLATR || InpSLATRMult <= 0.0)
   {
      Print("[CONFIG ERROR] Invalid SL ATR bounds.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpTPtoSLRatio <= 0.0 || InpMinTPtoSLRatio <= 0.0 || InpMinTPtoSLRatio > InpTPtoSLRatio)
   {
      Print("[CONFIG ERROR] Require 0 < InpMinTPtoSLRatio <= InpTPtoSLRatio.");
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

      // Skip duplicates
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

      bool needSigEMAs = (InpRequireSigEMAAlign || InpRequireSig200Align ||
                          InpEntryMode == ENTRY_TREND_EMA_PULLBACK || InpEntryMode == ENTRY_SWEEP_IN_TREND);
      int hB  = iBands(sym, InpSignalTF, InpBBPeriod, 0, InpBBDeviation, InpAppliedPrice);
      int hR  = iRSI(sym, InpSignalTF, InpRSIPeriod, InpAppliedPrice);
      int hA  = iATR(sym, InpSignalTF, InpATRPeriod);
      int hLA = iADX(sym, InpSignalTF, InpADXPeriod);
      int hHA = iADX(sym, InpTrendTF, InpH1ADXPeriod);
      int hHE = iMA(sym, InpTrendTF, InpTrendEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      int hMF = iMA(sym, InpMacroTF, InpMacroFastEMA, 0, MODE_EMA, PRICE_CLOSE);
      int hMS = iMA(sym, InpMacroTF, InpMacroSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
      int hMA = iADX(sym, InpMacroTF, 14);
      int hSF = needSigEMAs ? iMA(sym, InpSignalTF, InpSigFastEMAPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hSS = needSigEMAs ? iMA(sym, InpSignalTF, InpSigSlowEMAPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hST = (needSigEMAs && InpRequireSig200Align) ? iMA(sym, InpSignalTF, InpSigTrendEMAPeriod, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;
      int hD1 = InpUseD1Align ? iMA(sym, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE) : INVALID_HANDLE;

      if(hB == INVALID_HANDLE || hR == INVALID_HANDLE || hA == INVALID_HANDLE ||
         hLA == INVALID_HANDLE || hHA == INVALID_HANDLE || hHE == INVALID_HANDLE ||
         hMF == INVALID_HANDLE || hMS == INVALID_HANDLE || hMA == INVALID_HANDLE ||
         (needSigEMAs && (hSF == INVALID_HANDLE || hSS == INVALID_HANDLE)) ||
         (needSigEMAs && InpRequireSig200Align && hST == INVALID_HANDLE) ||
         (InpUseD1Align && hD1 == INVALID_HANDLE))
      {
         if(hB  != INVALID_HANDLE) IndicatorRelease(hB);
         if(hR  != INVALID_HANDLE) IndicatorRelease(hR);
         if(hA  != INVALID_HANDLE) IndicatorRelease(hA);
         if(hLA != INVALID_HANDLE) IndicatorRelease(hLA);
         if(hHA != INVALID_HANDLE) IndicatorRelease(hHA);
         if(hHE != INVALID_HANDLE) IndicatorRelease(hHE);
         if(hMF != INVALID_HANDLE) IndicatorRelease(hMF);
         if(hMS != INVALID_HANDLE) IndicatorRelease(hMS);
         if(hMA != INVALID_HANDLE) IndicatorRelease(hMA);
         if(hSF != INVALID_HANDLE) IndicatorRelease(hSF);
         if(hSS != INVALID_HANDLE) IndicatorRelease(hSS);
         if(hST != INVALID_HANDLE) IndicatorRelease(hST);
         if(hD1 != INVALID_HANDLE) IndicatorRelease(hD1);
         PrintFormat("[INIT WARN] Failed to create indicator handles for '%s' (err=%d) — skipping.", sym, GetLastError());
         continue;
      }

      int idx = g_symCount;
      ArrayResize(g_syms, idx + 1);
      g_syms[idx].symbol           = sym;
      ParseSymbolCurrencies(sym, g_syms[idx].baseCcy, g_syms[idx].quoteCcy);
      g_syms[idx].pipSize          = BotBridge_PipSize(sym);
      g_syms[idx].digits           = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      g_syms[idx].point            = SymbolInfoDouble(sym, SYMBOL_POINT);
      g_syms[idx].hBands           = hB;
      g_syms[idx].hRSI             = hR;
      g_syms[idx].hATR             = hA;
      g_syms[idx].hLtfADX          = hLA;
      g_syms[idx].hHtfADX          = hHA;
      g_syms[idx].hHtfEMA          = hHE;
      g_syms[idx].hMacroFastEMA    = hMF;
      g_syms[idx].hMacroSlowEMA    = hMS;
      g_syms[idx].hMacroADX        = hMA;
      g_syms[idx].hSigFastEMA      = hSF;
      g_syms[idx].hSigSlowEMA      = hSS;
      g_syms[idx].hSigTrendEMA     = hST;
      g_syms[idx].hD1EMA           = hD1;
      g_syms[idx].lastBarTime        = iTime(sym, InpSignalTF, 0);
      g_syms[idx].lastEntryBarTime   = 0;
      g_syms[idx].lastLossBarTime    = 0;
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

   g_eqCsvHandle = INVALID_HANDLE;
   g_lastEqBucketTime = 0;
   g_timerSet = false;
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

   PrintFormat("[INIT OK] %s v1.30 | ActiveSymbols(%d)=%s | SignalTF=%s TrendTF=%s MacroTF=%s | Align=%d Entry=%d | MaxGlobal=%d MaxPerCcy=%d | Risk=%.2f%% TP:SL=%.2f | Magic=%I64u",
               InpTradeComment, g_symCount, symListStr, EnumToString(InpSignalTF), EnumToString(InpTrendTF), EnumToString(InpMacroTF),
               (int)InpTrendAlignMode, (int)InpEntryMode, InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent, InpTPtoSLRatio, InpMagicNumber);

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "PortfolioMeanRev_EA", _Symbol, InpSignalTF,
                       "ACTIVE", InpTradeComment, GetSymbolSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "PortfolioMeanRev_EA", _Symbol, InpSignalTF,
                          StringFormat("%s | Symbols=%d | MaxGlobal=%d | MaxPerCcy=%d | Risk=%.2f%%",
                                       InpTradeComment, g_symCount, InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent),
                          StringFormat("{\"symbols_count\":%d,\"signal_tf\":\"%s\",\"trend_tf\":\"%s\","
                                       "\"max_global\":%d,\"max_per_ccy\":%d,\"risk_pct\":%.2f,\"tp_ratio\":%.2f}",
                                       g_symCount, EnumToString(InpSignalTF), EnumToString(InpTrendTF),
                                       InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent, InpTPtoSLRatio));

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

   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "PortfolioMeanRev_EA", _Symbol, InpSignalTF,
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

   // 1. Tick-safe Break-Even management on open positions
   if(!inRollover && InpBETriggerR > 0.0)
      ManageBreakEvenTicks();

   // 2. Scan each symbol once per closed bar on InpSignalTF
   int minSigBars   = MathMax(InpBBPeriod + 5, MathMax(InpSwingLookback + 4, InpADXPeriod + 5));
   if(InpEntryMode == ENTRY_SWEEP_RECLAIM || InpEntryMode == ENTRY_SWEEP_OR_BB_RECLAIM || InpEntryMode == ENTRY_SWEEP_IN_TREND)
      minSigBars = MathMax(minSigBars, InpSweepLookback + 5);
   if(InpRequireSigEMAAlign || InpEntryMode == ENTRY_TREND_EMA_PULLBACK || InpEntryMode == ENTRY_SWEEP_IN_TREND)
      minSigBars = MathMax(minSigBars, InpSigSlowEMAPeriod + 5);
   if(InpRequireSig200Align && (InpRequireSigEMAAlign || InpEntryMode == ENTRY_TREND_EMA_PULLBACK || InpEntryMode == ENTRY_SWEEP_IN_TREND))
      minSigBars = MathMax(minSigBars, InpSigTrendEMAPeriod + 5);
   int minTrdBars   = MathMax(InpTrendEMAPeriod + 5, InpH1ADXPeriod + 5);
   int minMacroBars = MathMax(MathMax(InpMacroFastEMA, InpMacroSlowEMA) + 5, 20);

   for(int i = 0; i < g_symCount; i++)
   {
      string sym = g_syms[i].symbol;
      if(Bars(sym, InpSignalTF) < minSigBars || Bars(sym, InpTrendTF) < minTrdBars)
         continue;
      if(InpTrendAlignMode != TREND_ALIGN_OFF && Bars(sym, InpMacroTF) < minMacroBars)
         continue;
      if(InpUseD1Align && Bars(sym, PERIOD_D1) < 55)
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

   // 3. Optional Chart HUD (suppressed during optimization)
   if(InpShowChartHUD && !MQLInfoInteger(MQL_OPTIMIZATION))
   {
      datetime nowLocal = TimeLocal();
      if(nowLocal - g_lastHudTime >= 5)
      {
         g_lastHudTime = nowLocal;
         UpdateChartHUD();
      }
   }

   // 4. Live Dashboard Heartbeat (auto-no-op in Strategy Tester)
   if(BotBridge_IsLiveRuntime())
   {
      double chartAtr = (g_symCount > 0) ? g_syms[0].lastATR : 0.0;
      BotBridge_Heartbeat(InpMagicNumber, "PortfolioMeanRev_EA", _Symbol, InpSignalTF,
                          (g_dailyHalted ? "HALTED" : (inRollover ? "ROLLOVER" : (IsWithinSessionWindow() ? "ACTIVE" : "OFF_SESSION"))),
                          InpTradeComment, GetSymbolSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), chartAtr);
   }
}

//+------------------------------------------------------------------+
//| Per-Symbol Closed-Bar Evaluation & Management                    |
//+------------------------------------------------------------------+
void ProcessSymbolNewBar(const int symIdx, const datetime currentBarTime, const bool inRollover)
{
   string sym = g_syms[symIdx].symbol;
   bool hasPos = HasSymbolPosition(sym);

   // 1. Active closed-bar management (Time-Stop & Adverse ADX Spike Exit)
   if(hasPos && !inRollover)
      ManagePositionNewBar(symIdx, currentBarTime);

   // Re-check if position was closed by Time-Stop or ADX Spike
   if(HasSymbolPosition(sym))
      return;

   // 2. Rollover, Session, Friday, and Dashboard Pause gates
   if(inRollover)
      return;

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      if(IsWithinSessionWindow())
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   if(!IsWithinSessionWindow())
      return;

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return;

   // 3. Portfolio Global Position Cap
   if(InpMaxGlobalPositions > 0 && CountGlobalPositions() >= InpMaxGlobalPositions)
      return;

   // 4. Symbol Cooldown & Loss Cooldown
   if(InpCooldownBars > 0 && g_syms[symIdx].lastEntryBarTime > 0)
   {
      int barsSinceEntry = iBarShift(sym, InpSignalTF, g_syms[symIdx].lastEntryBarTime);
      if(barsSinceEntry >= 0 && barsSinceEntry < InpCooldownBars)
         return;
   }
   UpdateLastLossBar(symIdx);
   if(InpLossCooldownBars > 0 && g_syms[symIdx].lastLossBarTime > 0)
   {
      int barsSinceLoss = iBarShift(sym, InpSignalTF, g_syms[symIdx].lastLossBarTime);
      if(barsSinceLoss >= 0 && barsSinceLoss < InpLossCooldownBars)
         return;
   }

   // 5. Daily Loss Circuit Breaker & Consecutive Loss Guards
   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      BotBridge_LogRiskGuard(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct));
      return;
   }
   g_dailyHalted = false;

   int symConsecLosses = 0, globalConsecLosses = 0;
   GetDailyLossStreaks(sym, symConsecLosses, globalConsecLosses);
   if(InpMaxConsecLossesSym > 0 && symConsecLosses >= InpMaxConsecLossesSym)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "SYM_CONSEC_LOSS_PAUSE", StringFormat("%d/%d", symConsecLosses, InpMaxConsecLossesSym));
      return;
   }
   if(InpMaxConsecLossesGlobal > 0 && globalConsecLosses >= InpMaxConsecLossesGlobal)
   {
      BotBridge_LogRiskGuard(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                             "GLOBAL_CONSEC_LOSS_PAUSE", StringFormat("%d/%d", globalConsecLosses, InpMaxConsecLossesGlobal));
      return;
   }

   // 6. News Blackout Gate
   string newsReason = "";
   if(IsSymbolInNewsBlackout(g_syms[symIdx], TimeCurrent(), newsReason))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "NEWS_BLACKOUT", newsReason);
      return;
   }

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   // 7. Read Dynamic Indicator Buffers (Strictly Closed Bars [1], [2], ...)
   double mid[], upper[], lower[], rsi[], atr[], ltfAdx[], htfAdx[], htfEma[];
   ArraySetAsSeries(mid,    true);
   ArraySetAsSeries(upper,  true);
   ArraySetAsSeries(lower,  true);
   ArraySetAsSeries(rsi,    true);
   ArraySetAsSeries(atr,    true);
   ArraySetAsSeries(ltfAdx, true);
   ArraySetAsSeries(htfAdx, true);
   ArraySetAsSeries(htfEma, true);

   if(CopyBuffer(g_syms[symIdx].hBands,  0, 0, 4, mid)    < 3 ||
      CopyBuffer(g_syms[symIdx].hBands,  1, 0, 4, upper)  < 3 ||
      CopyBuffer(g_syms[symIdx].hBands,  2, 0, 4, lower)  < 3 ||
      CopyBuffer(g_syms[symIdx].hRSI,    0, 0, 4, rsi)    < 3 ||
      CopyBuffer(g_syms[symIdx].hATR,    0, 0, 3, atr)    < 2 ||
      CopyBuffer(g_syms[symIdx].hLtfADX, 0, 0, 3, ltfAdx) < 2 ||
      CopyBuffer(g_syms[symIdx].hHtfADX, 0, 0, 4, htfAdx) < 3 ||
      CopyBuffer(g_syms[symIdx].hHtfEMA, 0, 0, 3, htfEma) < 2)
      return;

   double atr1 = atr[1];
   if(atr1 <= 0.0) return;
   g_syms[symIdx].lastATR = atr1;

   // 8. Regime Gate (H1/LTF ADX bounds & DI direction, Non-Rising H1 ADX, BB Width)
   if(InpMinH1ADX > 0.0 && htfAdx[1] < InpMinH1ADX)
      return;
   if(InpMaxH1ADX > 0.0 && htfAdx[1] > InpMaxH1ADX)
      return;
   if(InpBlockRisingH1ADX && (htfAdx[1] - htfAdx[2]) > InpMaxH1ADXRise)
      return;
   if(InpMinLTFADX > 0.0 && ltfAdx[1] < InpMinLTFADX)
      return;
   if(InpMaxLTFADX > 0.0 && ltfAdx[1] > InpMaxLTFADX)
      return;

   double bwATR = (upper[1] - lower[1]) / atr1;
   if(InpMinBBWidthATR > 0.0 && bwATR < InpMinBBWidthATR)
      return;
   if(InpMaxBBWidthATR > 0.0 && bwATR > InpMaxBBWidthATR)
      return;

   bool htfAllowBuy = true, htfAllowSell = true;
   if(InpHtfRequireDI)
   {
      double htfPlusDI[], htfMinusDI[];
      ArraySetAsSeries(htfPlusDI, true);
      ArraySetAsSeries(htfMinusDI, true);
      if(CopyBuffer(g_syms[symIdx].hHtfADX, 1, 0, 3, htfPlusDI) < 2 ||
         CopyBuffer(g_syms[symIdx].hHtfADX, 2, 0, 3, htfMinusDI) < 2)
         return;
      htfAllowBuy  = (htfPlusDI[1] > htfMinusDI[1]);
      htfAllowSell = (htfMinusDI[1] > htfPlusDI[1]);
   }
   if(InpHtfRequirePriceSide)
   {
      double htfClose1 = iClose(sym, InpTrendTF, 1);
      if(htfClose1 <= 0.0 || htfEma[1] <= 0.0)
         return;
      htfAllowBuy  = htfAllowBuy  && (htfClose1 > htfEma[1]);
      htfAllowSell = htfAllowSell && (htfClose1 < htfEma[1]);
   }

   bool ltfAllowBuy = true, ltfAllowSell = true;
   if(InpLtfRequireDI)
   {
      double ltfPlusDI[], ltfMinusDI[];
      ArraySetAsSeries(ltfPlusDI, true);
      ArraySetAsSeries(ltfMinusDI, true);
      if(CopyBuffer(g_syms[symIdx].hLtfADX, 1, 0, 3, ltfPlusDI) < 2 ||
         CopyBuffer(g_syms[symIdx].hLtfADX, 2, 0, 3, ltfMinusDI) < 2)
         return;
      ltfAllowBuy  = (ltfPlusDI[1] > ltfMinusDI[1]);
      ltfAllowSell = (ltfMinusDI[1] > ltfPlusDI[1]);
   }

   // 8b. Macro Trend Alignment Gate (Strictly Closed Bar [1] on InpMacroTF)
   bool macroAllowBuy  = true;
   bool macroAllowSell = true;
   if(InpTrendAlignMode != TREND_ALIGN_OFF)
   {
      double macroFast[], macroSlow[], macroAdx[], macroPlusDI[], macroMinusDI[];
      ArraySetAsSeries(macroFast,    true);
      ArraySetAsSeries(macroSlow,    true);
      ArraySetAsSeries(macroAdx,     true);
      ArraySetAsSeries(macroPlusDI,  true);
      ArraySetAsSeries(macroMinusDI, true);

      if(CopyBuffer(g_syms[symIdx].hMacroFastEMA, 0, 0, 4, macroFast) < 3 ||
         CopyBuffer(g_syms[symIdx].hMacroSlowEMA, 0, 0, 4, macroSlow) < 3)
         return;

      double macroClose1 = iClose(sym, InpMacroTF, 1);
      if(macroClose1 <= 0.0 || macroFast[1] <= 0.0 || macroSlow[1] <= 0.0)
         return;

      if(InpTrendAlignMode == TREND_ALIGN_WITH_MACRO)
      {
         bool macroAdxOk = true;
         if(InpMacroMinADX > 0.0)
         {
            if(CopyBuffer(g_syms[symIdx].hMacroADX, 0, 0, 3, macroAdx) < 2)
               return;
            macroAdxOk = (macroAdx[1] >= InpMacroMinADX);
         }
         bool macroSlopeBuy  = !InpMacroRequireSlope || (macroFast[1] > macroFast[2]);
         bool macroSlopeSell = !InpMacroRequireSlope || (macroFast[1] < macroFast[2]);
         bool macroDIBuy     = true;
         bool macroDISell    = true;
         if(InpMacroRequireDI)
         {
            if(CopyBuffer(g_syms[symIdx].hMacroADX, 1, 0, 3, macroPlusDI) < 2 ||
               CopyBuffer(g_syms[symIdx].hMacroADX, 2, 0, 3, macroMinusDI) < 2)
               return;
            macroDIBuy  = (macroPlusDI[1] > macroMinusDI[1]);
            macroDISell = (macroMinusDI[1] > macroPlusDI[1]);
         }
         macroAllowBuy  = macroAdxOk && macroSlopeBuy  && macroDIBuy  && (macroClose1 > macroSlow[1]) && (macroFast[1] > macroSlow[1]);
         macroAllowSell = macroAdxOk && macroSlopeSell && macroDISell && (macroClose1 < macroSlow[1]) && (macroFast[1] < macroSlow[1]);
      }
      else if(InpTrendAlignMode == TREND_ALIGN_NO_EXTREME_COUNTER)
      {
         bool macroStrong = true;
         if(InpMacroBlockADX > 0.0)
         {
            if(CopyBuffer(g_syms[symIdx].hMacroADX, 0, 0, 3, macroAdx) < 2)
               return;
            macroStrong = (macroAdx[1] >= InpMacroBlockADX);
         }
         bool strongBear = macroStrong && (macroClose1 < macroSlow[1]) && (macroFast[1] < macroSlow[1]);
         bool strongBull = macroStrong && (macroClose1 > macroSlow[1]) && (macroFast[1] > macroSlow[1]);
         macroAllowBuy   = !strongBear;
         macroAllowSell  = !strongBull;
      }
   }

   // 8b2. Optional Closed-Bar D1 EMA(50) Alignment & Slope Filter
   if(InpUseD1Align && g_syms[symIdx].hD1EMA != INVALID_HANDLE)
   {
      double d1Ema[];
      ArraySetAsSeries(d1Ema, true);
      if(CopyBuffer(g_syms[symIdx].hD1EMA, 0, 0, 4, d1Ema) < 3)
         return;
      double d1Close1 = iClose(sym, PERIOD_D1, 1);
      if(d1Close1 <= 0.0 || d1Ema[1] <= 0.0 || d1Ema[2] <= 0.0)
         return;
      macroAllowBuy  = macroAllowBuy  && (d1Close1 > d1Ema[1]) && (d1Ema[1] > d1Ema[2]);
      macroAllowSell = macroAllowSell && (d1Close1 < d1Ema[1]) && (d1Ema[1] < d1Ema[2]);
      if(!macroAllowBuy && !macroAllowSell)
         return;
   }

   bool dirAllowBuy  = macroAllowBuy  && htfAllowBuy  && ltfAllowBuy;
   bool dirAllowSell = macroAllowSell && htfAllowSell && ltfAllowSell;
   if(!dirAllowBuy && !dirAllowSell)
      return;

   // 8c. Optional Signal-TF EMA Buffers (Trend Pullback / Sweep-in-Trend)
   double sigFast1 = 0.0, sigFast2 = 0.0, sigSlow1 = 0.0, sigTrend1 = 0.0;
   if(g_syms[symIdx].hSigFastEMA != INVALID_HANDLE && g_syms[symIdx].hSigSlowEMA != INVALID_HANDLE)
   {
      double sf[], ss[];
      ArraySetAsSeries(sf, true);
      ArraySetAsSeries(ss, true);
      if(CopyBuffer(g_syms[symIdx].hSigFastEMA, 0, 0, 4, sf) < 3 ||
         CopyBuffer(g_syms[symIdx].hSigSlowEMA, 0, 0, 4, ss) < 3)
         return;
      sigFast1 = sf[1];
      sigFast2 = sf[2];
      sigSlow1 = ss[1];
      if(sigFast1 <= 0.0 || sigFast2 <= 0.0 || sigSlow1 <= 0.0)
         return;
   }
   if(g_syms[symIdx].hSigTrendEMA != INVALID_HANDLE)
   {
      double st[];
      ArraySetAsSeries(st, true);
      if(CopyBuffer(g_syms[symIdx].hSigTrendEMA, 0, 0, 3, st) < 2)
         return;
      sigTrend1 = st[1];
      if(sigTrend1 <= 0.0)
         return;
   }

   // 9. Price Bar Data & Spike/Body Exhaustion Guards (Closed Bars [1], [2])
   double open1  = iOpen(sym,  InpSignalTF, 1);
   double high1  = iHigh(sym,  InpSignalTF, 1);
   double low1   = iLow(sym,   InpSignalTF, 1);
   double close1 = iClose(sym, InpSignalTF, 1);
   double high2  = iHigh(sym,  InpSignalTF, 2);
   double low2   = iLow(sym,   InpSignalTF, 2);
   double close2 = iClose(sym, InpSignalTF, 2);

   if(open1 <= 0.0 || close1 <= 0.0 || high1 <= 0.0 || low1 <= 0.0)
      return;

   double barRange1 = high1 - low1;
   double barBody1  = MathAbs(close1 - open1);
   if(InpMaxSignalBarATR > 0.0 && barRange1 > atr1 * InpMaxSignalBarATR)
      return;
   if(InpMaxCandleBodyATR > 0.0 && barBody1 > atr1 * InpMaxCandleBodyATR)
      return;

   double priorLow1 = 0.0, priorHigh1 = 0.0, priorLow2 = 0.0, priorHigh2 = 0.0;
   if(InpEntryMode == ENTRY_SWEEP_RECLAIM || InpEntryMode == ENTRY_SWEEP_OR_BB_RECLAIM || InpEntryMode == ENTRY_SWEEP_IN_TREND)
   {
      int pLowIdx1  = iLowest(sym,  InpSignalTF, MODE_LOW,  InpSweepLookback, 2);
      int pHighIdx1 = iHighest(sym, InpSignalTF, MODE_HIGH, InpSweepLookback, 2);
      int pLowIdx2  = iLowest(sym,  InpSignalTF, MODE_LOW,  InpSweepLookback, 3);
      int pHighIdx2 = iHighest(sym, InpSignalTF, MODE_HIGH, InpSweepLookback, 3);
      if(pLowIdx1  >= 2) priorLow1  = iLow(sym,  InpSignalTF, pLowIdx1);
      if(pHighIdx1 >= 2) priorHigh1 = iHigh(sym, InpSignalTF, pHighIdx1);
      if(pLowIdx2  >= 3) priorLow2  = iLow(sym,  InpSignalTF, pLowIdx2);
      if(pHighIdx2 >= 3) priorHigh2 = iHigh(sym, InpSignalTF, pHighIdx2);
   }

   // 10. Evaluate Entry Signal (+1 BUY, -1 SELL, 0 NONE)
   int signal = EvaluateEntrySignal(open1, high1, low1, close1, high2, low2, close2,
                                    mid, upper, lower, rsi, htfEma[1], atr1,
                                    dirAllowBuy, dirAllowSell,
                                    priorLow1, priorHigh1, priorLow2, priorHigh2,
                                    sigFast1, sigFast2, sigSlow1, sigTrend1);
   if(signal == 0)
      return;

   // 11. Per-Currency Directional Exposure Cap
   string ccyReason = "";
   if(!CheckCurrencyExposureCap(g_syms[symIdx], signal, ccyReason))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "CURRENCY_EXPOSURE_CAP", ccyReason);
      return;
   }

   // 12. Entry Price, Structural SL, Calibrated TP, Spread & Lot Sizing
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return;

   double entryPrice = (signal > 0) ? ask : bid;
   double slDist = ComputeStructuralSLDist(sym, signal, entryPrice, atr1);
   if(slDist <= 0.0)
      return;

   double tpDist = ComputeTargetTPDist(sym, signal, entryPrice, mid[1], slDist);
   if(tpDist <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "MIDBAND_TOO_CLOSE", StringFormat("%s mid=%.5f", (signal > 0 ? "BUY" : "SELL"), mid[1]));
      return;
   }

   double pipSize    = g_syms[symIdx].pipSize;
   double spreadPx   = ask - bid;
   double spreadPips = (pipSize > 0.0) ? (spreadPx / pipSize) : 0.0;

   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "SPREAD_TOO_WIDE", StringFormat("%.2fp > %.2fp", spreadPips, InpMaxSpreadPips));
      return;
   }
   if(InpMaxSpreadToSLPct > 0.0 && ((spreadPx / slDist) * 100.0 > InpMaxSpreadToSLPct))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "SPREAD_SL_PCT", StringFormat("%.1f%% > %.1f%%", (spreadPx / slDist) * 100.0, InpMaxSpreadToSLPct));
      return;
   }
   if(InpMaxSpreadToTPPct > 0.0 && ((spreadPx / tpDist) * 100.0 > InpMaxSpreadToTPPct))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "SPREAD_TP_PCT", StringFormat("%.1f%% > %.1f%%", (spreadPx / tpDist) * 100.0, InpMaxSpreadToTPPct));
      return;
   }

   double lots = CalculateSymbolLotSize(sym, slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                  "LOT_SIZE_ZERO", (signal > 0 ? "BUY" : "SELL"));
      return;
   }

   if(!IsSymbolTradableAndFresh(sym))
      return;

   datetime nowSrv = TimeCurrent();
   if(nowSrv < g_syms[symIdx].closedBackoffUntil)
      return;

   // 13. Margin check (<= 85% free margin) & CTrade Execution
   ENUM_ORDER_TYPE orderType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double marginReq = 0.0;
   if(!OrderCalcMargin(orderType, sym, lots, entryPrice, marginReq))
      return;
   if(marginReq > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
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
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double actualRiskDist = (sl > 0.0) ? MathAbs(fillP - sl) : slDist;
      RegisterPositionRisk(sym, signal, fillP, sl, actualRiskDist);

      string dirStr = (signal > 0) ? "BUY" : "SELL";
      string featJson = StringFormat(
         "{\"rsi1\":%.2f,\"htf_adx1\":%.2f,\"ltf_adx1\":%.2f,\"bw_atr\":%.2f,\"tp_sl_ratio\":%.2f}",
         rsi[1], htfAdx[1], ltfAdx[1], bwATR, tpDist / slDist);

      PrintFormat("[PORTFOLIO MR OK] %s %.2f %s @ %.*f | SL=%.*f | TP=%.*f (%.2fR) | RSI=%.1f H1ADX=%.1f LTFADX=%.1f",
                  dirStr, lots, sym, digits, fillP, digits, sl, digits, tp, tpDist / slDist,
                  rsi[1], htfAdx[1], ltfAdx[1]);

      BotBridge_LogTradeOpen(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF, tk,
                             dirStr, lots, entryPrice, fillP, sl, tp,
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
      PrintFormat("[PORTFOLIO MR FAIL] %s %.2f %s | Retcode=%u (%s)",
                  (signal > 0 ? "BUY" : "SELL"), lots, sym,
                  rc, g_trade.ResultRetcodeDescription());
      BotBridge_LogOrderError(InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                              (signal > 0 ? "BUY" : "SELL"),
                              rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                              entryPrice, lots, sl, tp, InpTradeComment);
   }
}

//+------------------------------------------------------------------+
//| Evaluate Closed-Bar Entry Signal                                 |
//+------------------------------------------------------------------+
int EvaluateEntrySignal(const double open1, const double high1, const double low1, const double close1,
                        const double high2, const double low2, const double close2,
                        const double &mid[], const double &upper[], const double &lower[],
                        const double &rsi[], const double htfEma1, const double atr1,
                        const bool macroAllowBuy, const bool macroAllowSell,
                        const double priorLow1, const double priorHigh1,
                        const double priorLow2, const double priorHigh2,
                        const double sigFast1 = 0.0, const double sigFast2 = 0.0,
                        const double sigSlow1 = 0.0, const double sigTrend1 = 0.0)
{
   double minEmaDist = InpMinEMAStretchATR * atr1;
   double minSweepPx = InpMinSweepATR * atr1;
   double range1     = high1 - low1;
   double minBodyPx  = InpMinCandleBodyATR * atr1;
   double pbZone     = InpPullbackZoneATR * atr1;

   bool sigAlignBuy  = (!InpRequireSigEMAAlign || (sigFast1 > 0.0 && sigSlow1 > 0.0 && sigFast1 > sigSlow1 && sigFast1 > sigFast2))
                    && (!InpRequireSig200Align || (sigTrend1 > 0.0 && sigSlow1 > sigTrend1 && close1 > sigTrend1));
   bool sigAlignSell = (!InpRequireSigEMAAlign || (sigFast1 > 0.0 && sigSlow1 > 0.0 && sigFast1 < sigSlow1 && sigFast1 < sigFast2))
                    && (!InpRequireSig200Align || (sigTrend1 > 0.0 && sigSlow1 < sigTrend1 && close1 < sigTrend1));

   // --- BUY Setup (Oversold Stretch / Pullback / Turtle-Soup Sweep / Trend EMA Pullback) ---
   bool buyPierced = InpUseConsecutiveStretch
                     ? (low2 <= lower[2] && low1 <= lower[1])
                     : ((low2 <= lower[2]) || (low1 <= lower[1]));
   bool buyRsiExt  = InpUseConsecutiveStretch
                     ? (rsi[2] <= InpRSIOversold && rsi[1] <= InpRSIOversold)
                     : ((rsi[2] <= InpRSIOversold) || (rsi[1] <= InpRSIOversold));
   bool buyReclaim = !InpRequireReclaimClose || ((close1 > open1) && (close1 > lower[1]) && (close1 < mid[1]));
   bool buyBB      = buyPierced && buyRsiExt && buyReclaim && (close1 < mid[1]);

   bool buyCondA = InpUseConsecutiveStretch
                   ? (rsi[2] <= InpRSIOversold && low2 <= mid[2] && rsi[1] <= InpRSIOversold && low1 <= mid[1])
                   : ((rsi[1] <= InpRSIOversold && low1 <= mid[1]) || (rsi[2] <= InpRSIOversold && low2 <= mid[2]));
   bool buyCondB = InpUseConsecutiveStretch
                   ? (low2 <= lower[2] && rsi[2] <= (InpRSIOversold + 8.0) && low1 <= lower[1] && rsi[1] <= (InpRSIOversold + 8.0))
                   : ((low1 <= lower[1] && rsi[1] <= (InpRSIOversold + 8.0)) || (low2 <= lower[2] && rsi[2] <= (InpRSIOversold + 8.0)));
   bool buyPullback = (buyCondA || buyCondB) && buyReclaim && (close1 < upper[1]);

   bool buySweep1 = (priorLow1 > 0.0) && (low1 <= (priorLow1 - minSweepPx)) && (close1 > priorLow1);
   bool buySweep2 = (priorLow2 > 0.0) && (low2 <= (priorLow2 - minSweepPx)) && (close1 > priorLow2);
   bool buySweep  = (buySweep1 || buySweep2) && (close1 > open1) && (rsi[1] <= InpRSIOversold) && (close1 < upper[1]);

   bool buyTouchZone = (sigFast1 > 0.0 && sigFast2 > 0.0) && ((low1 <= (sigFast1 + pbZone)) || (low2 <= (sigFast2 + pbZone)));
   bool buyAbove200  = !InpRequireSig200Align || (sigTrend1 > 0.0 && low1 > sigTrend1 && low2 > sigTrend1);
   bool buyHoldSlow  = (sigSlow1 > 0.0) && (low1 >= (sigSlow1 - 0.50 * atr1));
   bool buyTrendPB   = (sigFast1 > 0.0 && sigSlow1 > 0.0 && sigFast1 > sigSlow1 && sigFast1 > sigFast2) &&
                       buyTouchZone && buyAbove200 && buyHoldSlow && (close1 > sigFast1) && (close1 > open1) &&
                       (rsi[1] >= 40.0 && rsi[1] <= 68.0);

   bool buySweepTrd1 = (priorLow1 > 0.0) && (low1 <= (priorLow1 - minSweepPx)) && (close1 > priorLow1);
   bool buySweepTrd2 = (priorLow2 > 0.0) && (low2 <= (priorLow2 - minSweepPx)) && (close2 <= priorLow2) && (close1 > priorLow2);
   bool buySweepTrd  = (buySweepTrd1 || buySweepTrd2) && (close1 > open1) &&
                       (sigFast1 <= 0.0 || close1 > sigFast1) &&
                       (!InpRequireSig200Align || (sigTrend1 > 0.0 && low1 > sigTrend1)) &&
                       (rsi[1] >= 35.0 && rsi[1] <= 68.0);

   bool buyTrigger = false;
   if(InpEntryMode == ENTRY_BB_AND_RSI)               buyTrigger = buyBB;
   else if(InpEntryMode == ENTRY_RSI_OR_BB_PULLBACK)  buyTrigger = buyPullback;
   else if(InpEntryMode == ENTRY_SWEEP_RECLAIM)       buyTrigger = buySweep;
   else if(InpEntryMode == ENTRY_SWEEP_OR_BB_RECLAIM) buyTrigger = (buyBB || buySweep);
   else if(InpEntryMode == ENTRY_TREND_EMA_PULLBACK)  buyTrigger = buyTrendPB;
   else if(InpEntryMode == ENTRY_SWEEP_IN_TREND)      buyTrigger = buySweepTrd;

   bool buyEmaDist  = (InpMinEMAStretchATR <= 0.0) || ((htfEma1 - MathMin(low1, low2)) >= minEmaDist);
   bool buyHook     = !InpRequireRSIHook || (rsi[1] > rsi[2]);
   bool buyClosePos = (InpMinClosePosPct <= 0.0) || (range1 > 0.0 && ((close1 - low1) / range1) >= InpMinClosePosPct);
   bool buyMinBody  = (InpMinCandleBodyATR <= 0.0) || ((close1 - open1) >= minBodyPx);

   if(macroAllowBuy && sigAlignBuy && buyTrigger && buyEmaDist && buyHook && buyClosePos && buyMinBody)
      return(1);

   // --- SELL Setup (Overbought Stretch / Pullback / Turtle-Soup Sweep / Trend EMA Pullback) ---
   bool sellPierced = InpUseConsecutiveStretch
                      ? (high2 >= upper[2] && high1 >= upper[1])
                      : ((high2 >= upper[2]) || (high1 >= upper[1]));
   bool sellRsiExt  = InpUseConsecutiveStretch
                      ? (rsi[2] >= InpRSIOverbought && rsi[1] >= InpRSIOverbought)
                      : ((rsi[2] >= InpRSIOverbought) || (rsi[1] >= InpRSIOverbought));
   bool sellReclaim = !InpRequireReclaimClose || ((close1 < open1) && (close1 < upper[1]) && (close1 > mid[1]));
   bool sellBB      = sellPierced && sellRsiExt && sellReclaim && (close1 > mid[1]);

   bool sellCondA = InpUseConsecutiveStretch
                    ? (rsi[2] >= InpRSIOverbought && high2 >= mid[2] && rsi[1] >= InpRSIOverbought && high1 >= mid[1])
                    : ((rsi[1] >= InpRSIOverbought && high1 >= mid[1]) || (rsi[2] >= InpRSIOverbought && high2 >= mid[2]));
   bool sellCondB = InpUseConsecutiveStretch
                    ? (high2 >= upper[2] && rsi[2] >= (InpRSIOverbought - 8.0) && high1 >= upper[1] && rsi[1] >= (InpRSIOverbought - 8.0))
                    : ((high1 >= upper[1] && rsi[1] >= (InpRSIOverbought - 8.0)) || (high2 >= upper[2] && rsi[2] >= (InpRSIOverbought - 8.0)));
   bool sellPullback = (sellCondA || sellCondB) && sellReclaim && (close1 > lower[1]);

   bool sellSweep1 = (priorHigh1 > 0.0) && (high1 >= (priorHigh1 + minSweepPx)) && (close1 < priorHigh1);
   bool sellSweep2 = (priorHigh2 > 0.0) && (high2 >= (priorHigh2 + minSweepPx)) && (close1 < priorHigh2);
   bool sellSweep  = (sellSweep1 || sellSweep2) && (close1 < open1) && (rsi[1] >= InpRSIOverbought) && (close1 > lower[1]);

   bool sellTouchZone = (sigFast1 > 0.0 && sigFast2 > 0.0) && ((high1 >= (sigFast1 - pbZone)) || (high2 >= (sigFast2 - pbZone)));
   bool sellBelow200  = !InpRequireSig200Align || (sigTrend1 > 0.0 && high1 < sigTrend1 && high2 < sigTrend1);
   bool sellHoldSlow  = (sigSlow1 > 0.0) && (high1 <= (sigSlow1 + 0.50 * atr1));
   bool sellTrendPB   = (sigFast1 > 0.0 && sigSlow1 > 0.0 && sigFast1 < sigSlow1 && sigFast1 < sigFast2) &&
                        sellTouchZone && sellBelow200 && sellHoldSlow && (close1 < sigFast1) && (close1 < open1) &&
                        (rsi[1] >= 32.0 && rsi[1] <= 60.0);

   bool sellSweepTrd1 = (priorHigh1 > 0.0) && (high1 >= (priorHigh1 + minSweepPx)) && (close1 < priorHigh1);
   bool sellSweepTrd2 = (priorHigh2 > 0.0) && (high2 >= (priorHigh2 + minSweepPx)) && (close2 >= priorHigh2) && (close1 < priorHigh2);
   bool sellSweepTrd  = (sellSweepTrd1 || sellSweepTrd2) && (close1 < open1) &&
                        (sigFast1 <= 0.0 || close1 < sigFast1) &&
                        (!InpRequireSig200Align || (sigTrend1 > 0.0 && high1 < sigTrend1)) &&
                        (rsi[1] >= 32.0 && rsi[1] <= 65.0);

   bool sellTrigger = false;
   if(InpEntryMode == ENTRY_BB_AND_RSI)               sellTrigger = sellBB;
   else if(InpEntryMode == ENTRY_RSI_OR_BB_PULLBACK)  sellTrigger = sellPullback;
   else if(InpEntryMode == ENTRY_SWEEP_RECLAIM)       sellTrigger = sellSweep;
   else if(InpEntryMode == ENTRY_SWEEP_OR_BB_RECLAIM) sellTrigger = (sellBB || sellSweep);
   else if(InpEntryMode == ENTRY_TREND_EMA_PULLBACK)  sellTrigger = sellTrendPB;
   else if(InpEntryMode == ENTRY_SWEEP_IN_TREND)      sellTrigger = sellSweepTrd;

   bool sellEmaDist  = (InpMinEMAStretchATR <= 0.0) || ((MathMax(high1, high2) - htfEma1) >= minEmaDist);
   bool sellHook     = !InpRequireRSIHook || (rsi[1] < rsi[2]);
   bool sellClosePos = (InpMinClosePosPct <= 0.0) || (range1 > 0.0 && ((high1 - close1) / range1) >= InpMinClosePosPct);
   bool sellMinBody  = (InpMinCandleBodyATR <= 0.0) || ((open1 - close1) >= minBodyPx);

   if(macroAllowSell && sigAlignSell && sellTrigger && sellEmaDist && sellHook && sellClosePos && sellMinBody)
      return(-1);

   return(0);
}

//+------------------------------------------------------------------+
//| Structural SL Distance (Clamped Within [MinSLATR, MaxSLATR])     |
//+------------------------------------------------------------------+
double ComputeStructuralSLDist(const string sym, const int signal, const double entryPrice, const double atr1)
{
   double swingDist = 0.0;
   int lookback = MathMax(1, InpSwingLookback);
   double buf = InpSwingBufferATR * atr1;

   if(signal > 0)
   {
      int idx = iLowest(sym, InpSignalTF, MODE_LOW, lookback, 1);
      if(idx >= 1)
      {
         double swLow = iLow(sym, InpSignalTF, idx);
         if(swLow > 0.0) swingDist = entryPrice - (swLow - buf);
      }
   }
   else
   {
      int idx = iHighest(sym, InpSignalTF, MODE_HIGH, lookback, 1);
      if(idx >= 1)
      {
         double swHigh = iHigh(sym, InpSignalTF, idx);
         if(swHigh > 0.0) swingDist = (swHigh + buf) - entryPrice;
      }
   }

   double rawSL = MathMax(InpSLATRMult * atr1, swingDist);
   double minSL = MathMax(InpMinSLATR * atr1, GetSymbolMinStopDist(sym));
   double maxSL = MathMax(minSL, InpMaxSLATR * atr1);

   if(rawSL < minSL) rawSL = minSL;
   if(rawSL > maxSL) rawSL = maxSL;
   return(rawSL);
}

//+------------------------------------------------------------------+
//| Target TP Distance (Fixed RR or Mid-Band Cap)                    |
//+------------------------------------------------------------------+
double ComputeTargetTPDist(const string sym, const int signal, const double entryPrice,
                           const double midBand1, const double slDist)
{
   double minStop = GetSymbolMinStopDist(sym);
   double maxTP   = MathMax(minStop, InpTPtoSLRatio * slDist);
   double minTP   = MathMax(minStop, InpMinTPtoSLRatio * slDist);

   if(InpTPMode == TP_FIXED_RR)
      return(maxTP);

   // TP_MIDBAND_CAP: cap at midband distance if valid, otherwise skip if midband < minTP
   double midDist = (signal > 0) ? (midBand1 - entryPrice) : (entryPrice - midBand1);
   if(midDist < minTP)
      return(0.0);

   return(MathMin(midDist, maxTP));
}

//+------------------------------------------------------------------+
//| Per-Currency Net Directional Exposure Cap                        |
//+------------------------------------------------------------------+
bool CheckCurrencyExposureCap(const SSymSlot &candSlot, const int candDir, string &outReason)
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

      // Buying BASE/QUOTE = +1 BASE, -1 QUOTE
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
//| Tick-Safe Break-Even Management Using Initial 1R Distance        |
//+------------------------------------------------------------------+
void ManageBreakEvenTicks()
{
   PruneClosedPositionRisks();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      string sym    = PositionGetString(POSITION_SYMBOL);
      int    sIdx   = FindSymSlotIndex(sym);
      if(!IsSymbolTradableAndFresh(sym)) continue;
      if(sIdx >= 0 && TimeCurrent() < g_syms[sIdx].closedBackoffUntil) continue;

      int    dir    = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double openP  = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL  = PositionGetDouble(POSITION_SL);
      double curTP  = PositionGetDouble(POSITION_TP);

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
                  BotBridge_LogTradeManage("TRADE_BE_MOVED", InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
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
                  BotBridge_LogTradeManage("TRADE_BE_MOVED", InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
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
//| Closed-Bar Time-Stop, RSI-Revert Profit Exit & ADX Spike Exit    |
//+------------------------------------------------------------------+
void ManagePositionNewBar(const int symIdx, const datetime currentBarTime)
{
   string sym = g_syms[symIdx].symbol;
   if(!IsSymbolTradableAndFresh(sym))
      return;
   if(TimeCurrent() < g_syms[symIdx].closedBackoffUntil)
      return;

   if(InpUseRSIRevertExit)
      SyncPositionRiskCache();

   double adxBuf[], rsiBuf[];
   ArraySetAsSeries(adxBuf, true);
   ArraySetAsSeries(rsiBuf, true);
   bool hasAdx = (CopyBuffer(g_syms[symIdx].hLtfADX, 0, 0, 3, adxBuf) >= 2);
   bool hasRsi = InpUseRSIRevertExit && (CopyBuffer(g_syms[symIdx].hRSI, 0, 0, 3, rsiBuf) >= 2);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;

      int    dir     = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      string dirStr  = (dir > 0) ? "BUY" : "SELL";
      double openP   = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL   = PositionGetDouble(POSITION_SL);
      double netProf = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      int    barsHeld   = iBarShift(sym, InpSignalTF, openTime);

      // 1. Time-Stop
      if(InpMaxHoldBars > 0 && barsHeld >= InpMaxHoldBars)
      {
         if(g_trade.PositionClose(tk))
         {
            PrintFormat("[TIME-STOP] %s Ticket=%I64u closed after %d/%d bars (PnL=%.2f).",
                        sym, tk, barsHeld, InpMaxHoldBars, netProf);
            BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                     tk, dirStr, StringFormat("Time-Stop (%d/%d bars)", barsHeld, InpMaxHoldBars));
         }
         else
         {
            uint rc = g_trade.ResultRetcode();
            if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
               HandleMarketClosedRetcode(symIdx, "CLOSE_TIMESTOP", rc, g_trade.ResultRetcodeDescription());
         }
         continue;
      }

      // 2. Optional RSI Revert-in-Profit Exit (100% Close, No Partial Closes; gated >= 1.1R when TP > SL)
      if(InpUseRSIRevertExit && hasRsi && barsHeld >= 1)
      {
         int rIdx = FindPosRiskIndex(tk);
         double riskDist = (rIdx >= 0 && g_posRisks[rIdx].initRiskDist > 0.0)
                           ? g_posRisks[rIdx].initRiskDist
                           : ((curSL > 0.0) ? MathAbs(openP - curSL) : 0.0);
         double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
         double bid = SymbolInfoDouble(sym, SYMBOL_BID);
         if(riskDist > 0.0 && ask > 0.0 && bid > 0.0)
         {
            double minRevertR = (InpTPMode == TP_FIXED_RR && InpTPtoSLRatio > 1.0)
                                ? MathMax(InpMinRevertProfitR, 1.10)
                                : InpMinRevertProfitR;
            double profitDist = (dir > 0) ? (bid - openP) : (openP - ask);
            bool rsiReverted  = (dir > 0) ? (rsiBuf[1] >= InpRSIRevertBuyExit)
                                          : (rsiBuf[1] <= InpRSIRevertSellExit);
            if(profitDist >= minRevertR * riskDist && rsiReverted)
            {
               if(g_trade.PositionClose(tk))
               {
                  PrintFormat("[RSI-REVERT EXIT] %s Ticket=%I64u closed (RSI=%.1f, Profit=%.2fR >= %.2fR, PnL=%.2f).",
                              sym, tk, rsiBuf[1], profitDist / riskDist, minRevertR, netProf);
                  BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                           tk, dirStr, StringFormat("RSI Revert %.1f (%.2fR)", rsiBuf[1], profitDist / riskDist));
               }
               else
               {
                  uint rc = g_trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                     HandleMarketClosedRetcode(symIdx, "CLOSE_RSI", rc, g_trade.ResultRetcodeDescription());
               }
               continue;
            }
         }
      }

      // 3. Adverse ADX Breakout Exit (if losing while Signal-TF ADX spikes above threshold)
      if(InpExitOnADXSpike && hasAdx && adxBuf[1] >= InpExitADXThreshold && netProf < 0.0)
      {
         if(g_trade.PositionClose(tk))
         {
            PrintFormat("[ADX-SPIKE EXIT] %s Ticket=%I64u closed (ADX=%.1f >= %.1f, PnL=%.2f).",
                        sym, tk, adxBuf[1], InpExitADXThreshold, netProf);
            BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "PortfolioMeanRev_EA", sym, InpSignalTF,
                                     tk, dirStr, StringFormat("ADX Spike %.1f >= %.1f", adxBuf[1], InpExitADXThreshold));
         }
         else
         {
            uint rc = g_trade.ResultRetcode();
            if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
               HandleMarketClosedRetcode(symIdx, "CLOSE_ADX", rc, g_trade.ResultRetcodeDescription());
         }
      }
   }
}

int FindSymSlotIndex(const string sym)
{
   for(int i = 0; i < g_symCount; i++)
      if(g_syms[i].symbol == sym) return(i);
   return(-1);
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
         PrintFormat("[PORTFOLIO MR SKIP] %s %s paused 5m | rc=%u (%s)",
                     g_syms[symIdx].symbol, opName, rc, rcDesc);
      }
   }
}

//+------------------------------------------------------------------+
//| Position Sizing, Accounting & Session Helpers                    |
//+------------------------------------------------------------------+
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

void GetDailyLossStreaks(const string sym, int &outSymConsecLosses, int &outGlobalConsecLosses)
{
   outSymConsecLosses    = 0;
   outGlobalConsecLosses = 0;

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime dayStart = StructToTime(dt);

   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return;

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(d, DEAL_PROFIT)
                    + HistoryDealGetDouble(d, DEAL_SWAP)
                    + HistoryDealGetDouble(d, DEAL_COMMISSION)
                    + HistoryDealGetDouble(d, DEAL_FEE);
         if(net < 0.0)      outGlobalConsecLosses++;
         else if(net > 0.0) outGlobalConsecLosses = 0;

         if(HistoryDealGetString(d, DEAL_SYMBOL) == sym)
         {
            if(net < 0.0)      outSymConsecLosses++;
            else if(net > 0.0) outSymConsecLosses = 0;
         }
      }
   }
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
      "%s v1.30 [%s] | %s -> %s (Macro %s) | Magic=%I64u %s\n"
      "Symbols(%d): %s\n"
      "Open: %d/%d | MaxPerCcy: %d | Risk: %.2f%% | TP:SL=%.2f | BE=%.2fR (+%.2fR)\n"
      "Daily P&L: %.2f%% | NewsFilter: %s (%dm) | Align=%d Entry=%d",
      InpTradeComment, accType, EnumToString(InpSignalTF), EnumToString(InpTrendTF), EnumToString(InpMacroTF), InpMagicNumber, stateTag,
      g_symCount, symSummary,
      CountGlobalPositions(), InpMaxGlobalPositions, InpMaxPerCurrency, InpRiskPercent, InpTPtoSLRatio, InpBETriggerR, InpBELockR,
      dailyPnLPct, (InpUseNewsFilter ? (g_newsLoaded ? "ON" : "NO_CSV") : "OFF"), InpNewsBufferMins,
      (int)InpTrendAlignMode, (int)InpEntryMode
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
