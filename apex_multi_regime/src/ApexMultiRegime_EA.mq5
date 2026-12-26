//+------------------------------------------------------------------+
//|                                          ApexMultiRegime_EA.mq5  |
//|     4-Year Multi-Regime 4-Sleeve Portfolio EA (2022-2025 Tested) |
//|     Magic Numbers: 750600-750603 | 0 Partial Closes | 1 Pos/Sym  |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Lab"
#property version   "2.30"
#property strict

#include <Trade/Trade.mqh>
#include <BotBridge/BotBridge.mqh>

enum ENUM_AMR_SLEEVE
{
   AMR_XAU_REBOUND = 0, // Sleeve 1: XAUUSDm NY-Close/Asia-Rebound (H1 WPR + D1 EMA50)
   AMR_IDX_D1      = 1, // Sleeve 2: US30/US500/USTEC/JP225 D1 RSI(2) Pullback
   AMR_VOL_MR      = 2, // Sleeve 3: D1 Vol-Gated Off-Session H1 BB+RSI Mean Reversion
   AMR_FX_CS_PB    = 3, // Sleeve 4: D1 Cross-Currency Strength Trend Pullback (H1 RSI14)
   AMR_IDX_H4      = 4  // Sleeve 5: Indices H4 RSI(2)/WPR Pullback (Strict TP > SL)
};

enum ENUM_AMR_PROF_EXIT
{
   AMR_EXIT_NONE        = 0,
   AMR_EXIT_XAU_RSI2    = 1, // H1 Close: Net>0 & H1 RSI(2) > Thresh / < 100-Thresh
   AMR_EXIT_IDX_SMA5    = 2, // D1 Close: Net>0 & D1 Close > D1 SMA(5)
   AMR_EXIT_H1_SMA_R2   = 3  // M15 Bar: (H1 Close or M15 Close)>=H1 SMA20 or H1 RSI(2)>=Thresh
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Portfolio Controls & Risk Caps ==="
input int      InpMaxGlobalPositions   = 24;     // Max Simultaneous Open Positions (This Magic)
input double   InpMaxDailyLossPct      = 2.50;   // Daily Loss Circuit Breaker (% Balance, 0=Off)
input double   InpMaxFallbackRiskPct   = 0.55;   // Max Allowed Risk % When Clamping Up to VolMin
input double   InpMaxLotSize           = 10.00;  // Max Lot Size Per Trade
input int      InpMaxSlippagePoints    = 20;     // Max Execution Slippage (Points)
input bool     InpAvoidFridayLateEntry = true;   // Block New Entries Late Friday
input int      InpFridayCutoffHour     = 19;     // Friday Cutoff Hour (GMT+0 Server)

input group "=== 2. Sleeve 1: XAUUSDm / Multi-Symbol WPR Rebound (H1) ==="
input bool     InpEnableXAURebound     = true;   // Enable Sleeve 1 (WPR10 + D1 EMA50 H1 Rebound)
input string   InpXAUSymbol            = "XAUUSDm"; // Symbol or CSV List (Metals / FX)
input double   InpXAURiskPct           = 0.32;   // Risk Per Trade (% Equity)
input int      InpXAUStartHour         = 19;     // Entry Window Start Hour (GMT+0)
input int      InpXAUEndHour           = 21;     // Entry Window End Hour (GMT+0, Inclusive)
input int      InpXAUWPRPeriod         = 10;     // H1 WPR Period
input double   InpXAUWPRThreshold      = -75.0;  // H1 WPR Buy Threshold (< -75 / Sell > -25)
input int      InpXAUD1EMAPeriod       = 50;     // D1 Trend EMA Period
input int      InpXAUD1SlopeShift      = 5;      // D1 EMA Slope Lookback (D1 Bars)
input double   InpXAUSLATRMult         = 2.50;   // SL (x H1 ATR)
input double   InpXAUTPATRMult         = 1.20;   // TP (x H1 ATR)
input bool     InpXAUUseRSI2Exit       = true;   // Enable Profit-Only H1 RSI(2) Exit (false=Hold to TP/SL)
input double   InpXAURSI2Exit          = 70.0;   // H1 Profit-Only Exit RSI(2) Threshold (>70 / <30)
input double   InpXAUMaxSpreadSLPct    = 25.0;   // Max Entry Spread (% of SL)
input bool     InpXAUAllowLong         = true;   // Allow Long Entries
input bool     InpXAUAllowShort        = true;   // Allow Short Entries
input bool     InpXAURequireConfirmBar = false;  // Require H1 Reversal Close (Close[1] vs Open[1])
input bool     InpXAUOnlyOnePerDay     = true;   // Max 1 Entry Per Symbol Per Calendar Day
input int      InpXAUMaxPerCcy         = 0;      // Max Concurrent FX Positions Per Currency (0=Off)
input double   InpXAUMinH1ADX          = 0.0;    // Min H1 ADX(14) Required (0=Off)
input double   InpXAUMaxH1ADX          = 0.0;    // Max Allowed H1 ADX(14) (0=Off)
input bool     InpXAUD1RequireEMA20Gt50 = false; // Require D1 EMA(20) Aligned w/ D1 EMA(50)
input double   InpXAUBETrigR           = 0.0;    // Positive BE Trigger (x SL, >=1.25 recommended, 0=Off)
input double   InpXAUBELockR           = 0.0;    // Positive BE Lock Level (x SL)

input group "=== 3. Sleeve 2: US30/US500/USTEC/JP225 D1 RSI(2) ==="
input bool     InpEnableIdxD1          = true;   // Enable Sleeve 2 (Indices D1 RSI2 Pullback)
input string   InpIdxD1Symbols         = "US30m,US500m,USTECm,JP225m"; // Indices CSV (Long Only)
input double   InpIdxD1RiskPct         = 0.32;   // Indices D1 Risk Per Trade (% Equity)
input double   InpIdxD1RSI2Max         = 10.0;   // D1 RSI(2) Oversold Threshold (<)
input int      InpIdxD1EMAFast         = 50;     // D1 Slope EMA Period
input int      InpIdxD1EMASlow         = 200;    // D1 Macro Trend EMA Period
input bool     InpIdxD1RequireEMA50Gt200 = false; // Require D1 EMA(Fast) > EMA(Slow)
input int      InpIdxD1MaxPositions    = 0;      // Max Concurrent IDX_D1 Positions (0=Off)
input double   InpIdxD1SLATRMult       = 2.50;   // Indices D1 SL (x D1 ATR)
input double   InpIdxD1TPATRMult       = 1.20;   // Indices D1 TP (x D1 ATR)
input double   InpIdxD1BETrigATR       = 0.50;   // BE Trigger Profit Distance (x D1 ATR, 0=Off)
input double   InpIdxD1BEBufATR        = 0.05;   // BE Positive Profit Buffer Above Spread (x D1 ATR)
input bool     InpIdxD1UseSMA5Exit     = true;   // Enable Profit-Only D1 > SMA(5) Exit (false=Hold to TP/SL)
input double   InpIdxD1SMA5MinR        = 0.00;   // Min R-Multiple Before SMA(5) Exit (0=Any Net>0)
input double   InpIdxD1MaxSpreadSLPct  = 25.0;   // Max Entry Spread (% of SL)

input group "=== 4. Sleeve 3: D1 Vol-Gated Off-Session Mean Reversion ==="
input bool     InpEnableVolMR          = true;   // Enable Sleeve 3 (Vol-Gated Off-Session MR)
input string   InpVolMRSymbols         = "AUDCADm,AUDCHFm,AUDUSDm,CADCHFm,EURAUDm,EURCADm,EURGBPm,EURUSDm,GBPAUDm,GBPUSDm,EURCHFm,GBPCHFm,GBPCADm,NZDCHFm,AUDNZDm,XAUUSDm,UKOILm,USOILm"; // Vol-MR Symbols CSV
input double   InpVolMRRiskPct         = 0.38;   // Vol-MR Risk Per Trade (% Equity)
input string   InpVolMRHoursCSV        = "18,19,20,23,0,1,2,3,5,6"; // Allowed GMT+0 Hours (Excl Rollover 21-22 & Tokyo 04)
input double   InpVolMRMaxATRRatio     = 1.00;   // Max D1 ATR(14)/ATR(100) Volatility Gate (<=)
input double   InpVolMRMinZ            = 2.10;   // Min |H1 BB Z-Score(20)| (>=)
input double   InpVolMRRSILow          = 22.0;   // H1 RSI(14) Oversold (<=)
input double   InpVolMRRSIHigh         = 78.0;   // H1 RSI(14) Overbought (>=)
input double   InpVolMRSLDATR          = 2.00;   // SL Distance (x D1 ATR)
input double   InpVolMRTPRatio         = 0.80;   // TP : SL Ratio
input double   InpVolMRBETrigR         = 0.35;   // MFE Trigger for Positive BE Lock (x SL)
input double   InpVolMRBELockR         = 0.12;   // Positive BE SL Lock Level (x SL)
input double   InpVolMRDynRSI2Exit     = 85.0;   // H1 Dynamic Exit RSI(2) (>=85 / <=15)
input bool     InpVolMRDynRequireNet   = true;   // Require Net>0 for Vol-MR Dyn H1 Exit
input int      InpVolMRMaxPerCcy       = 2;      // Max Concurrent FX Positions Per Currency (0=Off)
input int      InpVolMRFriCloseHour    = 19;     // Friday Position Close Hour (GMT+0, -1=Off)
input int      InpVolMRMaxHoldM15      = 192;    // Max Hold (M15 Bars, 192=48h)
input double   InpVolMRMaxSpreadSLPct  = 8.0;    // Max Entry Spread (% of SL)

input group "=== 5. Sleeve 4: D1 Cross-Currency Strength Trend Pullback ==="
input bool     InpEnableFXCSPB         = true;   // Enable Sleeve 4 (FX D1 Currency Strength Pullback)
input string   InpCSPBTradeSymbols     = "AUDCADm,AUDCHFm,AUDJPYm,AUDNZDm,AUDUSDm,CADCHFm,CHFJPYm,EURAUDm,EURCADm,EURGBPm,EURJPYm,EURUSDm,GBPJPYm,GBPUSDm,NZDCADm,NZDCHFm,NZDUSDm,USDCADm,USDCHFm,USDJPYm"; // Low-Spread Pairs CSV (SP25)
input string   InpCSPBAll26CSV         = "AUDCADm,AUDCHFm,AUDJPYm,AUDNZDm,AUDUSDm,CADCHFm,CADJPYm,CHFJPYm,EURAUDm,EURCADm,EURCHFm,EURGBPm,EURJPYm,EURUSDm,GBPAUDm,GBPCADm,GBPCHFm,GBPJPYm,GBPUSDm,NZDCADm,NZDCHFm,NZDJPYm,NZDUSDm,USDCADm,USDCHFm,USDJPYm"; // All 26 FX Feed Universe
input double   InpCSPBRiskPct          = 0.42;   // CS-PB Risk Per Trade (% Equity)
input double   InpCSPBMinStrengthDiff  = 1.10;   // Min |D1 CS[Base] - CS[Quote]| (>=)
input double   InpCSPBRSI14Low         = 25.0;   // H1 RSI(14) Oversold for Longs (<=)
input double   InpCSPBRSI14High        = 75.0;   // H1 RSI(14) Overbought for Shorts (>=)
input double   InpCSPBMinSwapPts       = -6.0;   // Min Allowed Swap Points (>=, Blocks Toxic Carry)
input int      InpCSPBMaxPerCcy        = 2;      // Max Concurrent Positions Per Currency (0=Off)
input double   InpCSPBSLD1ATR          = 2.00;   // SL Distance (x Wilder D1 ATR14, or H1 ATR if UseH1ATR)
input double   InpCSPBTPRatio          = 0.80;   // TP : SL Ratio
input double   InpCSPBBETrigR          = 0.00;   // Positive BE Trigger (x SL, 0=Off)
input double   InpCSPBBELockR          = 0.00;   // Positive BE Lock (x SL)
input bool     InpCSPBUseDynExit       = true;   // Enable H1 SMA20/RSI2 Dynamic Exit (false=Hold to TP/SL)
input double   InpCSPBDynRSI2Exit      = 85.0;   // H1 Profit-Only Dynamic Exit RSI(2) (>=85 / <=15)
input bool     InpCSPBDynRequireNet    = true;   // Require Net>0 for CS-PB Dyn H1 Exit
input int      InpCSPBFriCloseHour     = -1;     // Friday Position Close Hour (GMT+0, -1=Off)
input int      InpCSPBMaxHoldM15       = 192;    // Max Hold (M15 Bars, 192=48h, 0=Off)
input double   InpCSPBMaxSpreadSLPct   = 8.0;    // Max Entry Spread (% of SL)
input int      InpCSPBStartHour        = 0;      // CS-PB Entry Start Hour (GMT+0)
input int      InpCSPBEndHour          = 23;     // CS-PB Entry End Hour (GMT+0, Inclusive)
input bool     InpCSPBUseH1ATR         = false;  // Scale CS-PB SL/TP by H1 ATR(14) Instead of D1 ATR
input bool     InpCSPBRequireConfirmBar = false; // Require H1 Reversal Close (Close[1] vs Open[1])
input double   InpCSPBMinH1ADX         = 0.0;    // Min H1 ADX(14) Required (0=Off)

input group "=== 5B. Sleeve 5: Indices H4 RSI(2)/WPR Pullback (TP > SL) ==="
input bool     InpEnableIdxH4          = false;  // Enable Sleeve 5 (Indices H4 Pullback)
input string   InpIdxH4Symbols         = "JP225m,US30m,US500m,USTECm,DE40m"; // Indices H4 Symbols CSV
input double   InpIdxH4RiskPct         = 0.22;   // Indices H4 Risk Per Trade (% Equity)
input bool     InpIdxH4AllowShorts     = false;  // Allow Short Pullbacks in H4 Downtrends
input int      InpIdxH4MaxPositions    = 2;      // Max Concurrent IDX_H4 Positions (0=Off)
input double   InpIdxH4RSI2Max         = 12.0;   // H4 RSI(2) Oversold Threshold (<, 0=Off)
input double   InpIdxH4WPRLevel        = -85.0;  // H4 WPR(10) Oversold Threshold (<, 0=Off)
input bool     InpIdxH4RequireConfirm  = false;  // Require H4 Reversal Candle (Close[1] vs Open[1])
input double   InpIdxH4MinADX          = 0.0;    // Min H4 ADX(14) Required (0=Off)
input double   InpIdxH4SLATRMult       = 1.60;   // Indices H4 SL (x H4 ATR)
input double   InpIdxH4TPATRMult       = 2.88;   // Indices H4 TP (x H4 ATR)
input double   InpIdxH4MaxSpreadSLPct  = 20.0;   // Max Entry Spread (% of SL)

input group "=== 6. Safety Lock, Identification & Tester Output ==="
input bool     InpAllowLiveTrading     = false;  // SAFETY LOCK: Must be true on Real Accounts
input ulong    InpMagicNumber          = 750600; // Unique Magic Number
input string   InpTradeComment         = "Amr";  // Comment Prefix
input bool     InpShowChartHUD         = true;   // Show On-Chart HUD
input string   InpTesterEquityFile     = "amr_equity.csv"; // Strategy Tester Equity CSV

//+------------------------------------------------------------------+
//| Structures & Globals                                             |
//+------------------------------------------------------------------+
struct SAmrSlot
{
   ENUM_AMR_SLEEVE    sleeve;
   ENUM_AMR_PROF_EXIT profExit;
   ENUM_TIMEFRAMES    evalTF;
   string             symbol;
   string             tag;
   string             commentTag;
   bool               allowLong;
   bool               allowShort;
   double             riskPct;
   double             maxSpreadPct;
   bool               spreadCheckTP; // false -> % of SL, true -> % of TP
   int                maxHoldM15;

   double             pipSize;
   int                digits;
   double             point;

   // Indicator handles
   int                hH1ATR;
   int                hH1WPR;
   int                hH1RSI2;
   int                hH1RSI14;
   int                hH1Bands;
   int                hH1ADX;
   int                hH4ATR;
   int                hH4Bands;
   int                hH4ADX;
   int                hH4WPR10;
   int                hH4RSI2;
   int                hH4EMA50;
   int                hH4EMA200;
   int                hD1ATR;
   int                hD1EMA20;
   int                hD1EMA50;
   int                hD1EMA200;
   int                hD1RSI2;
   int                hD1SMA5;

   // State tracking
   datetime           lastEvalBarTime;
   datetime           lastM15ManageBar;
   datetime           lastPexBarTime;
   datetime           lastExitM15Bar;
   int                lastTradeDayKey;
   double             lastATR;
   ulong              beArmedTicket;
   double             entryRefATR;
   double             entrySLDist;
};

struct SCsFeed
{
   string symbol;
   int    baseCcy;
   int    quoteCcy;
};

struct SPendingEntry
{
   int      slotIdx;
   datetime barTime;
   double   priority;
   int      signal;
   double   slDist;
   double   tpDist;
   double   refATR;
};

CTrade      g_trade;
SAmrSlot    g_slots[];
int         g_slotCount     = 0;
SCsFeed     g_csFeeds[];
int         g_csFeedCount   = 0;
bool        g_allowedVolHours[24];
bool        g_dailyHalted   = false;
datetime    g_lastHudTime   = 0;
datetime    g_lastCloseFailLog = 0;
int         g_eqCsvHandle   = INVALID_HANDLE;
datetime    g_lastEqBarTime = 0;

// Cross-currency D1 strength cache (refreshed once per H1 bar)
datetime    g_lastCsH1Time = 0;
double      g_ccyD1Z[8];
string      g_ccyNames[8] = {"USD","EUR","GBP","JPY","CHF","CAD","AUD","NZD"};

int FindCcyIdx(const string ccy)
{
   for(int i = 0; i < 8; i++)
      if(g_ccyNames[i] == ccy) return(i);
   return(-1);
}

void ParseVolHoursCSV(const string csv)
{
   for(int h = 0; h < 24; h++) g_allowedVolHours[h] = false;
   string parts[];
   int n = StringSplit(csv, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string p = parts[i];
      StringTrimLeft(p); StringTrimRight(p);
      if(StringLen(p) == 0) continue;
      int hv = (int)StringToInteger(p);
      if(hv >= 0 && hv < 24) g_allowedVolHours[hv] = true;
   }
}

void ReleaseHandleSafe(int &h)
{
   if(h != INVALID_HANDLE)
   {
      IndicatorRelease(h);
      h = INVALID_HANDLE;
   }
}

void ReleaseAllHandles()
{
   for(int i = 0; i < g_slotCount; i++)
   {
      ReleaseHandleSafe(g_slots[i].hH1ATR);
      ReleaseHandleSafe(g_slots[i].hH1WPR);
      ReleaseHandleSafe(g_slots[i].hH1RSI2);
      ReleaseHandleSafe(g_slots[i].hH1RSI14);
      ReleaseHandleSafe(g_slots[i].hH1Bands);
      ReleaseHandleSafe(g_slots[i].hH1ADX);
      ReleaseHandleSafe(g_slots[i].hH4ATR);
      ReleaseHandleSafe(g_slots[i].hH4Bands);
      ReleaseHandleSafe(g_slots[i].hH4ADX);
      ReleaseHandleSafe(g_slots[i].hH4WPR10);
      ReleaseHandleSafe(g_slots[i].hH4RSI2);
      ReleaseHandleSafe(g_slots[i].hH4EMA50);
      ReleaseHandleSafe(g_slots[i].hH4EMA200);
      ReleaseHandleSafe(g_slots[i].hD1ATR);
      ReleaseHandleSafe(g_slots[i].hD1EMA20);
      ReleaseHandleSafe(g_slots[i].hD1EMA50);
      ReleaseHandleSafe(g_slots[i].hD1EMA200);
      ReleaseHandleSafe(g_slots[i].hD1RSI2);
      ReleaseHandleSafe(g_slots[i].hD1SMA5);
   }
   ArrayResize(g_slots, 0);
   g_slotCount = 0;

   ArrayResize(g_csFeeds, 0);
   g_csFeedCount = 0;
}

bool AddAmrSlot(const ENUM_AMR_SLEEVE sleeve, const ENUM_AMR_PROF_EXIT profExit,
                const ENUM_TIMEFRAMES evalTF, const string rawSym, const string tag,
                const bool allowLong, const bool allowShort, const double riskPct,
                const double maxSpreadPct, const bool spreadCheckTP, const int maxHoldM15)
{
   string sym = rawSym;
   StringTrimLeft(sym); StringTrimRight(sym);
   if(StringLen(sym) == 0) return(false);

   if(!SymbolSelect(sym, true))
   {
      PrintFormat("[INIT WARN] %s/%s: SymbolSelect failed — skipping.", tag, sym);
      return(false);
   }
   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_DISABLED)
   {
      PrintFormat("[INIT WARN] %s/%s: Trade disabled — skipping.", tag, sym);
      return(false);
   }

   SAmrSlot s;
   s.sleeve           = sleeve;
   s.profExit         = profExit;
   s.evalTF           = evalTF;
   s.symbol           = sym;
   s.tag              = tag;
   s.commentTag       = StringSubstr(InpTradeComment + ":" + tag, 0, 30);
   s.allowLong        = allowLong;
   s.allowShort       = allowShort;
   s.riskPct          = riskPct;
   s.maxSpreadPct     = maxSpreadPct;
   s.spreadCheckTP    = spreadCheckTP;
   s.maxHoldM15       = maxHoldM15;
   s.pipSize          = BotBridge_PipSize(sym);
   s.digits           = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   s.point            = SymbolInfoDouble(sym, SYMBOL_POINT);

   s.hH1ATR = INVALID_HANDLE; s.hH1WPR = INVALID_HANDLE; s.hH1RSI2 = INVALID_HANDLE;
   s.hH1RSI14 = INVALID_HANDLE; s.hH1Bands = INVALID_HANDLE; s.hH1ADX = INVALID_HANDLE;
   s.hH4ATR = INVALID_HANDLE; s.hH4Bands = INVALID_HANDLE; s.hH4ADX = INVALID_HANDLE;
   s.hH4WPR10 = INVALID_HANDLE; s.hH4RSI2 = INVALID_HANDLE; s.hH4EMA50 = INVALID_HANDLE; s.hH4EMA200 = INVALID_HANDLE;
   s.hD1ATR = INVALID_HANDLE; s.hD1EMA20 = INVALID_HANDLE; s.hD1EMA50 = INVALID_HANDLE; s.hD1EMA200 = INVALID_HANDLE;
   s.hD1RSI2 = INVALID_HANDLE; s.hD1SMA5 = INVALID_HANDLE;

   s.lastEvalBarTime  = 0;
   s.lastM15ManageBar = 0;
   s.lastPexBarTime   = 0;
   s.lastExitM15Bar   = 0;
   s.lastTradeDayKey  = 0;
   s.lastATR          = 0.0;
   s.beArmedTicket    = 0;
   s.entryRefATR      = 0.0;
   s.entrySLDist      = 0.0;

   bool ok = true;
   if(sleeve == AMR_XAU_REBOUND)
   {
      s.hH1ATR   = iATR(sym, PERIOD_H1, 14);
      s.hH1WPR   = iWPR(sym, PERIOD_H1, InpXAUWPRPeriod);
      s.hH1RSI2  = iRSI(sym, PERIOD_H1, 2, PRICE_CLOSE);
      s.hH1ADX   = iADX(sym, PERIOD_H1, 14);
      s.hD1EMA20 = iMA(sym, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1EMA50 = iMA(sym, PERIOD_D1, InpXAUD1EMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      ok = (s.hH1ATR != INVALID_HANDLE && s.hH1WPR != INVALID_HANDLE &&
            s.hH1RSI2 != INVALID_HANDLE && s.hH1ADX != INVALID_HANDLE &&
            s.hD1EMA20 != INVALID_HANDLE && s.hD1EMA50 != INVALID_HANDLE);
   }
   else if(sleeve == AMR_IDX_D1)
   {
      s.hD1ATR    = iATR(sym, PERIOD_D1, 14);
      s.hD1EMA50  = iMA(sym, PERIOD_D1, InpIdxD1EMAFast, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1EMA200 = iMA(sym, PERIOD_D1, InpIdxD1EMASlow, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1RSI2   = iRSI(sym, PERIOD_D1, 2, PRICE_CLOSE);
      s.hD1SMA5   = iMA(sym, PERIOD_D1, 5, 0, MODE_SMA, PRICE_CLOSE);
      ok = (s.hD1ATR != INVALID_HANDLE && s.hD1EMA50 != INVALID_HANDLE &&
            s.hD1EMA200 != INVALID_HANDLE && s.hD1RSI2 != INVALID_HANDLE && s.hD1SMA5 != INVALID_HANDLE);
   }
   else if(sleeve == AMR_VOL_MR)
   {
      s.hH1Bands = iBands(sym, PERIOD_H1, 20, 0, 1.0, PRICE_CLOSE);
      s.hH1RSI14 = iRSI(sym, PERIOD_H1, 14, PRICE_CLOSE);
      s.hH1RSI2  = iRSI(sym, PERIOD_H1, 2, PRICE_CLOSE);
      ok = (s.hH1Bands != INVALID_HANDLE && s.hH1RSI14 != INVALID_HANDLE &&
            s.hH1RSI2 != INVALID_HANDLE);
   }
   else if(sleeve == AMR_FX_CS_PB)
   {
      s.hH1Bands = iBands(sym, PERIOD_H1, 20, 0, 1.0, PRICE_CLOSE);
      s.hH1RSI14 = iRSI(sym, PERIOD_H1, 14, PRICE_CLOSE);
      s.hH1RSI2  = iRSI(sym, PERIOD_H1, 2, PRICE_CLOSE);
      s.hH1ATR   = iATR(sym, PERIOD_H1, 14);
      s.hH1ADX   = iADX(sym, PERIOD_H1, 14);
      ok = (s.hH1Bands != INVALID_HANDLE && s.hH1RSI14 != INVALID_HANDLE &&
            s.hH1RSI2 != INVALID_HANDLE && s.hH1ATR != INVALID_HANDLE && s.hH1ADX != INVALID_HANDLE);
   }
   else if(sleeve == AMR_IDX_H4)
   {
      s.hH4ATR    = iATR(sym, PERIOD_H4, 14);
      s.hH4EMA50  = iMA(sym, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4EMA200 = iMA(sym, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4RSI2   = iRSI(sym, PERIOD_H4, 2, PRICE_CLOSE);
      s.hH4WPR10  = iWPR(sym, PERIOD_H4, 10);
      s.hH4ADX    = iADX(sym, PERIOD_H4, 14);
      ok = (s.hH4ATR != INVALID_HANDLE && s.hH4EMA50 != INVALID_HANDLE &&
            s.hH4EMA200 != INVALID_HANDLE && s.hH4RSI2 != INVALID_HANDLE &&
            s.hH4WPR10 != INVALID_HANDLE && s.hH4ADX != INVALID_HANDLE);
   }

   if(!ok)
   {
      ReleaseHandleSafe(s.hH1ATR); ReleaseHandleSafe(s.hH1WPR); ReleaseHandleSafe(s.hH1RSI2);
      ReleaseHandleSafe(s.hH1RSI14); ReleaseHandleSafe(s.hH1Bands); ReleaseHandleSafe(s.hH1ADX);
      ReleaseHandleSafe(s.hH4ATR); ReleaseHandleSafe(s.hH4Bands); ReleaseHandleSafe(s.hH4ADX);
      ReleaseHandleSafe(s.hH4WPR10); ReleaseHandleSafe(s.hH4RSI2); ReleaseHandleSafe(s.hH4EMA50); ReleaseHandleSafe(s.hH4EMA200);
      ReleaseHandleSafe(s.hD1ATR); ReleaseHandleSafe(s.hD1EMA20); ReleaseHandleSafe(s.hD1EMA50); ReleaseHandleSafe(s.hD1EMA200);
      ReleaseHandleSafe(s.hD1RSI2); ReleaseHandleSafe(s.hD1SMA5);
      PrintFormat("[INIT WARN] %s/%s: Indicator handle failed (err=%d) — skipping.", tag, sym, GetLastError());
      return(false);
   }

   ArrayResize(g_slots, g_slotCount + 1);
   g_slots[g_slotCount] = s;
   g_slotCount++;
   return(true);
}

void AddCSVSlots(const ENUM_AMR_SLEEVE sleeve, const ENUM_AMR_PROF_EXIT profExit,
                 const ENUM_TIMEFRAMES evalTF, const string csv, const string tag,
                 const bool allowLong, const bool allowShort, const double riskPct,
                 const double maxSpreadPct, const bool spreadCheckTP, const int maxHoldM15)
{
   string parts[];
   int n = StringSplit(csv, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string sym = parts[i];
      StringTrimLeft(sym); StringTrimRight(sym);
      if(StringLen(sym) == 0) continue;
      bool dup = false;
      for(int j = 0; j < g_slotCount; j++)
         if(g_slots[j].sleeve == sleeve && g_slots[j].symbol == sym) { dup = true; break; }
      if(!dup)
         AddAmrSlot(sleeve, profExit, evalTF, sym, tag, allowLong, allowShort,
                    riskPct, maxSpreadPct, spreadCheckTP, maxHoldM15);
   }
}

void InitCsFeeds()
{
   ArrayResize(g_csFeeds, 0);
   g_csFeedCount = 0;
   string parts[];
   int n = StringSplit(InpCSPBAll26CSV, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string sym = parts[i];
      StringTrimLeft(sym); StringTrimRight(sym);
      if(StringLen(sym) < 6) continue;
      if(!SymbolSelect(sym, true)) continue;
      int b = FindCcyIdx(StringSubstr(sym, 0, 3));
      int q = FindCcyIdx(StringSubstr(sym, 3, 3));
      if(b < 0 || q < 0) continue;
      SCsFeed f;
      f.symbol   = sym;
      f.baseCcy  = b;
      f.quoteCcy = q;
      ArrayResize(g_csFeeds, g_csFeedCount + 1);
      g_csFeeds[g_csFeedCount] = f;
      g_csFeedCount++;
   }
}

//+------------------------------------------------------------------+
//| Exact Closed-D1 Wilder ATR(14), ATR(100) & EMA(20) Helper        |
//+------------------------------------------------------------------+
bool GetD1WilderStats(const string sym, double &outClose1, double &outEMA20,
                      double &outATR14, double &outATR100)
{
   outClose1 = 0.0; outEMA20 = 0.0; outATR14 = 0.0; outATR100 = 0.0;
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, PERIOD_D1, 1, 400, rates);
   if(copied < 110) return(false);

   int oldest = copied - 1;
   double ema20 = rates[oldest].close;
   double kEma  = 2.0 / 21.0;
   double tr0   = rates[oldest].high - rates[oldest].low;
   double atr14 = tr0, atr100 = tr0, sum14 = tr0, sum100 = tr0;

   for(int idx = 1; idx < copied; idx++)
   {
      int k = oldest - idx;
      double c = rates[k].close;
      ema20 = c * kEma + ema20 * (1.0 - kEma);

      double tr = MathMax(rates[k].high - rates[k].low,
                          MathMax(MathAbs(rates[k].high - rates[k + 1].close),
                                  MathAbs(rates[k].low  - rates[k + 1].close)));
      if(idx < 14)
      {
         sum14 += tr;
         atr14 = sum14 / (double)(idx + 1);
      }
      else
         atr14 = (atr14 * 13.0 + tr) / 14.0;

      if(idx < 100)
      {
         sum100 += tr;
         atr100 = sum100 / (double)(idx + 1);
      }
      else
         atr100 = (atr100 * 99.0 + tr) / 100.0;
   }

   outClose1 = rates[0].close;
   outEMA20  = ema20;
   outATR14  = atr14;
   outATR100 = atr100;
   return(outClose1 > 0.0 && outATR14 > 0.0 && outATR100 > 0.0);
}

//+------------------------------------------------------------------+
//| Initialization & Deinitialization                                |
//+------------------------------------------------------------------+
int OnInit()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveTrading)
   {
      Print("[SAFETY LOCK] Real account detected while InpAllowLiveTrading=false. Refusing to trade.");
      return(INIT_FAILED);
   }
   if(InpMagicNumber == 0)
   {
      Print("[INIT ERROR] InpMagicNumber must be non-zero.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetAsyncMode(false);

   ParseVolHoursCSV(InpVolMRHoursCSV);
   ArrayResize(g_slots, 0);
   g_slotCount = 0;

   if(InpEnableXAURebound)
   {
      ENUM_AMR_PROF_EXIT xauEx = (InpXAUUseRSI2Exit && InpXAURSI2Exit > 0.0 && InpXAURSI2Exit < 100.0)
                                 ? AMR_EXIT_XAU_RSI2 : AMR_EXIT_NONE;
      AddCSVSlots(AMR_XAU_REBOUND, xauEx, PERIOD_H1, InpXAUSymbol, "XAU_REB",
                  InpXAUAllowLong, InpXAUAllowShort, InpXAURiskPct, InpXAUMaxSpreadSLPct, false, 0);
   }

   if(InpEnableIdxD1)
      AddCSVSlots(AMR_IDX_D1, (InpIdxD1UseSMA5Exit ? AMR_EXIT_IDX_SMA5 : AMR_EXIT_NONE),
                  PERIOD_D1, InpIdxD1Symbols, "IDX_D1",
                  true, false, InpIdxD1RiskPct, InpIdxD1MaxSpreadSLPct, false, 0);

   if(InpEnableVolMR)
      AddCSVSlots(AMR_VOL_MR, AMR_EXIT_H1_SMA_R2, PERIOD_H1, InpVolMRSymbols, "VOL_MR",
                  true, true, InpVolMRRiskPct, InpVolMRMaxSpreadSLPct, false, InpVolMRMaxHoldM15);

   if(InpEnableFXCSPB)
   {
      InitCsFeeds();
      AddCSVSlots(AMR_FX_CS_PB, (InpCSPBUseDynExit ? AMR_EXIT_H1_SMA_R2 : AMR_EXIT_NONE),
                  PERIOD_H1, InpCSPBTradeSymbols, "FX_CSPB",
                  true, true, InpCSPBRiskPct, InpCSPBMaxSpreadSLPct, false, InpCSPBMaxHoldM15);
   }

   if(InpEnableIdxH4)
      AddCSVSlots(AMR_IDX_H4, AMR_EXIT_NONE, PERIOD_H4, InpIdxH4Symbols, "IDX_H4",
                  true, InpIdxH4AllowShorts, InpIdxH4RiskPct, InpIdxH4MaxSpreadSLPct, false, 0);

   if(g_slotCount == 0)
   {
      Print("[INIT ERROR] Zero valid slots initialized.");
      ReleaseAllHandles();
      return(INIT_FAILED);
   }

   g_eqCsvHandle = INVALID_HANDLE;
   g_lastEqBarTime = 0;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   EventSetTimer(60);
   PrintFormat("[INIT OK] ApexMultiRegime_EA v2.30 | Slots=%d | Feeds=%d | Magic=%I64u",
               g_slotCount, g_csFeedCount, InpMagicNumber);

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "ApexMultiRegime_EA", _Symbol, PERIOD_CURRENT,
                       "ACTIVE", InpTradeComment, GetSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "ApexMultiRegime_EA", _Symbol, PERIOD_CURRENT,
                          StringFormat("%s | Slots=%d", InpTradeComment, g_slotCount),
                          StringFormat("{\"slots\":%d}", g_slotCount));
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_eqCsvHandle != INVALID_HANDLE)
   {
      datetime finalT = TimeCurrent();
      if(finalT > g_lastEqBarTime)
         FileWrite(g_eqCsvHandle, TimeToString(finalT, TIME_DATE | TIME_MINUTES),
                   DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
                   DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
      FileFlush(g_eqCsvHandle);
      FileClose(g_eqCsvHandle);
      g_eqCsvHandle = INVALID_HANDLE;
   }
   ReleaseAllHandles();
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      Comment("");
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "ApexMultiRegime_EA", _Symbol, PERIOD_CURRENT,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
}

//+------------------------------------------------------------------+
//| Main Processing Loops                                            |
//+------------------------------------------------------------------+
void RecordTesterEquityIfNewBar()
{
   if(g_eqCsvHandle == INVALID_HANDLE) return;
   datetime nowT = TimeCurrent();
   datetime bucket15m = (nowT / 900) * 900;
   if(bucket15m == 0 || bucket15m <= g_lastEqBarTime) return;
   g_lastEqBarTime = bucket15m;
   FileWrite(g_eqCsvHandle, TimeToString(bucket15m, TIME_DATE | TIME_MINUTES),
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
}

void OnTick()  { ProcessAllSlots(); }
void OnTimer() { ProcessAllSlots(); }

void ProcessAllSlots()
{
   RecordTesterEquityIfNewBar();

   SPendingEntry pending[];
   int pendCount = 0;

   for(int i = 0; i < g_slotCount; i++)
   {
      string sym = g_slots[i].symbol;
      ENUM_TIMEFRAMES tf = g_slots[i].evalTF;
      if(Bars(sym, PERIOD_H1) < 210 || Bars(sym, PERIOD_D1) < 120)
         continue;
      if(tf == PERIOD_H4 && Bars(sym, PERIOD_H4) < 210)
         continue;

      // 1. Intrabar / M15-bar management for open position in this slot
      ulong openTk = FindSlotPositionTicket(sym, g_slots[i].commentTag);
      if(openTk > 0)
      {
         ManageOpenSlotPosition(i, openTk);
         datetime bt = iTime(sym, tf, 0);
         if(bt != 0) g_slots[i].lastEvalBarTime = bt;
         continue;
      }

      // 2. Entry evaluation strictly on new closed bar of slot's evalTF
      datetime barTime = iTime(sym, tf, 0);
      if(barTime == 0) continue;
      if(g_slots[i].lastEvalBarTime == 0)
      {
         g_slots[i].lastEvalBarTime = barTime;
         continue;
      }
      if(barTime != g_slots[i].lastEvalBarTime)
      {
         if(g_slots[i].sleeve == AMR_FX_CS_PB)
         {
            SPendingEntry pe;
            if(EvaluateCSPBCandidate(i, barTime, pe))
            {
               ArrayResize(pending, pendCount + 1);
               pending[pendCount] = pe;
               pendCount++;
            }
            else if((TimeCurrent() - barTime) >= 1200)
               g_slots[i].lastEvalBarTime = barTime;
         }
         else
         {
            bool done = EvaluateEntryForSlot(i, barTime);
            if(done || (TimeCurrent() - barTime) >= 1200)
               g_slots[i].lastEvalBarTime = barTime;
         }
         g_lastHudTime = 0;
      }
   }

   // Execute CS_PB candidates sorted by highest |CS[base] - CS[quote]| priority
   if(pendCount > 0)
   {
      for(int a = 0; a < pendCount - 1; a++)
         for(int b = a + 1; b < pendCount; b++)
            if(pending[b].priority > pending[a].priority)
            {
               SPendingEntry tmp = pending[a];
               pending[a] = pending[b];
               pending[b] = tmp;
            }

      for(int p = 0; p < pendCount; p++)
      {
         int idx = pending[p].slotIdx;
         bool execDone = ExecuteCSPBCandidate(idx, pending[p]);
         if(execDone || (TimeCurrent() - pending[p].barTime) >= 1200)
            g_slots[idx].lastEvalBarTime = pending[p].barTime;
      }
   }

   if(InpShowChartHUD && !MQLInfoInteger(MQL_OPTIMIZATION))
   {
      datetime nowLoc = TimeLocal();
      if(nowLoc - g_lastHudTime >= 5)
      {
         g_lastHudTime = nowLoc;
         UpdateHUD();
      }
   }

   if(BotBridge_IsLiveRuntime())
   {
      double atr0 = (g_slotCount > 0) ? g_slots[0].lastATR : 0.0;
      BotBridge_Heartbeat(InpMagicNumber, "ApexMultiRegime_EA", _Symbol, PERIOD_CURRENT,
                          (g_dailyHalted ? "HALTED" : "ACTIVE"), InpTradeComment,
                          GetSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), atr0);
   }
}

//+------------------------------------------------------------------+
//| Position Management: Positive BE-Lock, Profit Exit, MaxHold      |
//+------------------------------------------------------------------+
void TryMoveSLPositiveBE(const int idx, const ulong tk, const string sym, const int dir,
                         const double entry, const double curSL, const double curTP,
                         const double bid, const double ask, const double trigPrice, const double newSLRaw)
{
   if(g_slots[idx].beArmedTicket == tk) return;
   bool triggered = (dir > 0) ? (bid >= trigPrice) : (ask <= trigPrice);
   if(!triggered) return;

   int digits = g_slots[idx].digits;
   double newSL = NormalizeDouble(newSLRaw, digits);
   double minStop = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) * g_slots[idx].point;
   bool validDist = (dir > 0) ? ((bid - newSL) >= minStop) : ((newSL - ask) >= minStop);
   bool better    = (dir > 0) ? (curSL <= 0.0 || newSL > curSL + g_slots[idx].point)
                              : (curSL <= 0.0 || newSL < curSL - g_slots[idx].point);
   if(validDist && better)
   {
      if(g_trade.PositionModify(tk, newSL, curTP))
      {
         g_slots[idx].beArmedTicket = tk;
         PrintFormat("[AMR BE+] %s %s Ticket=%I64u SL->%.*f",
                     g_slots[idx].tag, sym, tk, digits, newSL);
      }
   }
}

void ManageOpenSlotPosition(const int idx, const ulong tk)
{
   if(!PositionSelectByTicket(tk)) return;

   string sym    = g_slots[idx].symbol;
   int dir       = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   double entry  = PositionGetDouble(POSITION_PRICE_OPEN);
   double curSL  = PositionGetDouble(POSITION_SL);
   double curTP  = PositionGetDouble(POSITION_TP);
   double netOpen = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0) return;
   double spPx = MathMax(0.0, ask - bid);

   // Recover SL distance if EA restarted mid-trade
   double slDist = g_slots[idx].entrySLDist;
   if(slDist <= 0.0 && curSL > 0.0)
      slDist = MathAbs(entry - curSL);

   // 1. Positive BE Lock checks (tick/M15 level, matches conservative simulation)
   if(g_slots[idx].sleeve == AMR_XAU_REBOUND && InpXAUBETrigR > 0.0 && slDist > 0.0)
   {
      double trig = entry + dir * InpXAUBETrigR * slDist;
      double lock = entry + dir * InpXAUBELockR * slDist;
      TryMoveSLPositiveBE(idx, tk, sym, dir, entry, curSL, curTP, bid, ask, trig, lock);
   }
   else if(g_slots[idx].sleeve == AMR_IDX_D1 && InpIdxD1BETrigATR > 0.0)
   {
      double refATR = g_slots[idx].entryRefATR;
      if(refATR <= 0.0 && slDist > 0.0 && InpIdxD1SLATRMult > 0.0)
         refATR = slDist / InpIdxD1SLATRMult;
      if(refATR > 0.0)
      {
         double trig = entry + InpIdxD1BETrigATR * refATR;
         double lock = entry + spPx + InpIdxD1BEBufATR * refATR;
         TryMoveSLPositiveBE(idx, tk, sym, 1, entry, curSL, curTP, bid, ask, trig, lock);
      }
   }
   else if(g_slots[idx].sleeve == AMR_VOL_MR && InpVolMRBETrigR > 0.0 && slDist > 0.0)
   {
      double trig = entry + dir * InpVolMRBETrigR * slDist;
      double lock = entry + dir * InpVolMRBELockR * slDist;
      TryMoveSLPositiveBE(idx, tk, sym, dir, entry, curSL, curTP, bid, ask, trig, lock);
   }
   else if(g_slots[idx].sleeve == AMR_FX_CS_PB && InpCSPBBETrigR > 0.0 && slDist > 0.0)
   {
      double trig = entry + dir * InpCSPBBETrigR * slDist;
      double lock = entry + dir * InpCSPBBELockR * slDist;
      TryMoveSLPositiveBE(idx, tk, sym, dir, entry, curSL, curTP, bid, ask, trig, lock);
   }

   // Re-select ticket in case PositionModify succeeded
   if(!PositionSelectByTicket(tk)) return;
   netOpen = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

   bool shouldClose = false;
   string reason = "";

   // 2a. Pre-weekend Friday Close checked every tick so weekend gap cannot slip through
   int friCloseHr = (g_slots[idx].sleeve == AMR_VOL_MR) ? InpVolMRFriCloseHour :
                    ((g_slots[idx].sleeve == AMR_FX_CS_PB) ? InpCSPBFriCloseHour : -1);
   if(friCloseHr >= 0)
   {
      MqlDateTime nowDt; TimeToStruct(TimeCurrent(), nowDt);
      if(nowDt.day_of_week == 5 && nowDt.hour >= friCloseHr)
      {
         shouldClose = true;
         reason = StringFormat("FriClose%d", friCloseHr);
      }
   }

   datetime m15Now = iTime(sym, PERIOD_M15, 0);
   bool newM15 = (m15Now != 0 && m15Now != g_slots[idx].lastM15ManageBar);
   if(newM15) g_slots[idx].lastM15ManageBar = m15Now;

   // 2b. MaxHold check on M15 bar boundaries
   if(!shouldClose && newM15 && g_slots[idx].maxHoldM15 > 0)
   {
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      int m15Held = iBarShift(sym, PERIOD_M15, openTime);
      if(m15Held >= g_slots[idx].maxHoldM15)
      {
         shouldClose = true;
         reason = StringFormat("MaxHoldM15 %d", m15Held);
      }
   }

   // 3. Causal Dynamic Indicator Exits (VOL_MR & CS_PB share AMR_EXIT_H1_SMA_R2)
   if(!shouldClose && g_slots[idx].profExit == AMR_EXIT_H1_SMA_R2 && newM15)
   {
      bool reqNet   = (g_slots[idx].sleeve == AMR_FX_CS_PB) ? InpCSPBDynRequireNet : InpVolMRDynRequireNet;
      double r2Trig = (g_slots[idx].sleeve == AMR_FX_CS_PB) ? InpCSPBDynRSI2Exit   : InpVolMRDynRSI2Exit;
      if(!reqNet || netOpen > 0.0)
      {
         double mid[], r2[];
         ArraySetAsSeries(mid, true); ArraySetAsSeries(r2, true);
         if(CopyBuffer(g_slots[idx].hH1Bands, 0, 0, 3, mid) >= 2 &&
            CopyBuffer(g_slots[idx].hH1RSI2, 0, 0, 3, r2) >= 2)
         {
            double refC = (g_slots[idx].sleeve == AMR_FX_CS_PB)
                          ? iClose(sym, PERIOD_M15, 1)
                          : iClose(sym, PERIOD_H1, 1);
            if(refC > 0.0 &&
               ((dir > 0 && (refC >= mid[1] || r2[1] >= r2Trig)) ||
                (dir < 0 && (refC <= mid[1] || r2[1] <= (100.0 - r2Trig)))))
            {
               shouldClose = true;
               reason = StringFormat("DynH1(R2=%.1f)", r2[1]);
            }
         }
      }
   }
   else if(!shouldClose && (g_slots[idx].profExit == AMR_EXIT_XAU_RSI2 || g_slots[idx].profExit == AMR_EXIT_IDX_SMA5))
   {
      ENUM_TIMEFRAMES ptf = g_slots[idx].evalTF;
      datetime curEvalBar = iTime(sym, ptf, 0);
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      int barsHeld = iBarShift(sym, ptf, openTime);
      if(barsHeld >= 1 && curEvalBar != 0 && curEvalBar != g_slots[idx].lastPexBarTime)
      {
         g_slots[idx].lastPexBarTime = curEvalBar;
         if(netOpen > 0.0)
         {
            if(g_slots[idx].profExit == AMR_EXIT_XAU_RSI2 && InpXAUUseRSI2Exit && InpXAURSI2Exit > 0.0 && InpXAURSI2Exit < 100.0)
         {
            double r2[];
            ArraySetAsSeries(r2, true);
            if(CopyBuffer(g_slots[idx].hH1RSI2, 0, 0, 3, r2) >= 2)
            {
               if((dir > 0 && r2[1] > InpXAURSI2Exit) || (dir < 0 && r2[1] < (100.0 - InpXAURSI2Exit)))
               {
                  shouldClose = true;
                  reason = StringFormat("XauRSI2(%.1f)", r2[1]);
               }
            }
         }
         else if(g_slots[idx].profExit == AMR_EXIT_IDX_SMA5)
         {
            bool minROk = true;
            if(InpIdxD1SMA5MinR > 0.0 && slDist > 0.0)
               minROk = ((bid - entry) >= InpIdxD1SMA5MinR * slDist);
            if(minROk)
            {
               double s5[];
               ArraySetAsSeries(s5, true);
               if(CopyBuffer(g_slots[idx].hD1SMA5, 0, 0, 3, s5) >= 2)
               {
                  double d1c1 = iClose(sym, PERIOD_D1, 1);
                  if(dir > 0 && d1c1 > s5[1])
                  {
                     shouldClose = true;
                     reason = "IdxD1>SMA5";
                  }
               }
            }
         }
         }
      }
   }

   if(shouldClose)
   {
      g_trade.SetTypeFillingBySymbol(sym);
      if(g_trade.PositionClose(tk))
      {
         g_slots[idx].lastExitM15Bar = iTime(sym, PERIOD_M15, 0);
         PrintFormat("[AMR EXIT] %s %s Ticket=%I64u (%s) Net=%.2f",
                     g_slots[idx].tag, sym, tk, reason, netOpen);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "ApexMultiRegime_EA",
                                  sym, g_slots[idx].evalTF, tk, (dir > 0 ? "BUY" : "SELL"), reason);
      }
      else
      {
         uint rc = g_trade.ResultRetcode();
         datetime nowT = TimeCurrent();
         if((rc != TRADE_RETCODE_MARKET_CLOSED && rc != TRADE_RETCODE_PRICE_OFF) || (nowT - g_lastCloseFailLog) >= 3600)
         {
            g_lastCloseFailLog = nowT;
            PrintFormat("[AMR CLOSE FAIL] %s %s Ticket=%I64u (%s) rc=%u (%s)",
                        g_slots[idx].tag, sym, tk, reason,
                        rc, g_trade.ResultRetcodeDescription());
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Refresh 8-Currency Closed-D1 Strength Cache Once Per H1 Bar      |
//+------------------------------------------------------------------+
bool RefreshD1CurrencyStrength(const datetime h1BarTime)
{
   if(h1BarTime == g_lastCsH1Time && g_lastCsH1Time != 0)
      return(true);

   double csum[8]; int ccnt[8];
   for(int c = 0; c < 8; c++) { csum[c] = 0.0; ccnt[c] = 0; g_ccyD1Z[c] = 0.0; }

   int validPairs = 0;
   for(int i = 0; i < g_csFeedCount; i++)
   {
      double d1c1 = 0.0, d1e20 = 0.0, d1a14 = 0.0, d1a100 = 0.0;
      if(!GetD1WilderStats(g_csFeeds[i].symbol, d1c1, d1e20, d1a14, d1a100))
         continue;

      double z20 = (d1c1 - d1e20) / d1a14;
      csum[g_csFeeds[i].baseCcy]  += z20; ccnt[g_csFeeds[i].baseCcy]++;
      csum[g_csFeeds[i].quoteCcy] -= z20; ccnt[g_csFeeds[i].quoteCcy]++;
      validPairs++;
   }
   if(validPairs < 20)
      return(false);

   for(int c = 0; c < 8; c++)
      if(ccnt[c] > 0) g_ccyD1Z[c] = csum[c] / (double)ccnt[c];

   g_lastCsH1Time = h1BarTime;
   return(true);
}

int CountCurrencyPositions(const int ccyIdx)
{
   if(ccyIdx < 0 || ccyIdx >= 8) return(0);
   string code = g_ccyNames[ccyIdx];
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      string psym = PositionGetString(POSITION_SYMBOL);
      if(StringLen(psym) < 6) continue;
      if(StringSubstr(psym, 0, 3) == code || StringSubstr(psym, 3, 3) == code)
         count++;
   }
   return(count);
}

//+------------------------------------------------------------------+
//| Shared Entry Validation & Execution                              |
//+------------------------------------------------------------------+
bool PassCommonSlotEntryGuards(const int idx, MqlDateTime &outDt)
{
   string sym = g_slots[idx].symbol;
   if(HasAnySymbolPosition(sym)) return(false);
   if(g_slots[idx].lastExitM15Bar == iTime(sym, PERIOD_M15, 0)) return(false);
   if(BotBridge_IsPaused(InpMagicNumber)) return(false);

   TimeToStruct(TimeCurrent(), outDt);
   if(outDt.day_of_week == 0 || outDt.day_of_week == 6) return(false);
   if(InpAvoidFridayLateEntry && outDt.day_of_week == 5 && outDt.hour >= InpFridayCutoffHour)
      return(false);

   if(InpMaxGlobalPositions > 0 && CountGlobalPositions() >= InpMaxGlobalPositions)
      return(false);

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct)) { g_dailyHalted = true; return(false); }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return(false);
   return(true);
}

bool ExecuteSlotOrder(const int idx, const int signal, const double slDist,
                      const double tpDist, const double refATR, const MqlDateTime &dt)
{
   string sym  = g_slots[idx].symbol;
   string cTag = g_slots[idx].commentTag;

   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   datetime lastQuoteTime = (datetime)SymbolInfoInteger(sym, SYMBOL_TIME);
   if(lastQuoteTime > 0 && (TimeCurrent() - lastQuoteTime) > 300)
      return(false);

   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid) return(false);

   double spreadPx = ask - bid;
   double denom = g_slots[idx].spreadCheckTP ? tpDist : slDist;
   if(g_slots[idx].maxSpreadPct > 0.0 && spreadPx > (g_slots[idx].maxSpreadPct / 100.0) * denom)
      return(true);

   double lots = CalculateSlotLotSize(sym, slDist, g_slots[idx].riskPct);
   if(lots <= 0.0) return(true);

   double entryPrice = (signal > 0) ? ask : bid;
   int digits = g_slots[idx].digits;
   double sl = NormalizeDouble(entryPrice - signal * slDist, digits);
   double tp = NormalizeDouble(entryPrice + signal * tpDist, digits);

   g_trade.SetTypeFillingBySymbol(sym);
   bool ok = (signal > 0)
             ? g_trade.Buy(lots, sym, entryPrice, sl, tp, cTag)
             : g_trade.Sell(lots, sym, entryPrice, sl, tp, cTag);

   if(ok)
   {
      g_slots[idx].lastTradeDayKey = dt.year * 10000 + dt.mon * 100 + dt.day;
      g_slots[idx].entryRefATR     = refATR;
      g_slots[idx].entrySLDist     = slDist;
      g_slots[idx].beArmedTicket   = 0;

      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      string dirStr = (signal > 0) ? "BUY" : "SELL";
      double spPips = (g_slots[idx].pipSize > 0.0) ? (spreadPx / g_slots[idx].pipSize) : 0.0;

      PrintFormat("[AMR OK] %s %s %.2f %s @ %.*f | SL=%.*f TP=%.*f",
                  g_slots[idx].tag, dirStr, lots, sym, digits, fillP, digits, sl, digits, tp);

      BotBridge_LogTradeOpen(InpMagicNumber, "ApexMultiRegime_EA", sym, g_slots[idx].evalTF, tk,
                             dirStr, lots, entryPrice, fillP, sl, tp,
                             spPips, g_slots[idx].lastATR, cTag,
                             StringFormat("{\"sleeve\":\"%s\",\"rr\":%.2f}", g_slots[idx].tag, tpDist / slDist),
                             g_slots[idx].pipSize);
      return(true);
   }
   uint rc = g_trade.ResultRetcode();
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
      return(false);
   PrintFormat("[AMR FAIL] %s %s %.2f %s | rc=%u (%s)",
               g_slots[idx].tag, (signal > 0 ? "BUY" : "SELL"), lots, sym, rc, g_trade.ResultRetcodeDescription());
   return(true);
}

bool EvaluateEntryForSlot(const int idx, const datetime curBarTime)
{
   MqlDateTime dt;
   if(!PassCommonSlotEntryGuards(idx, dt)) return(true);

   double slDist = 0.0, tpDist = 0.0, refATR = 0.0, prio = 0.0;
   int signal = EvaluateSleeveSignal(idx, dt, curBarTime, slDist, tpDist, refATR, prio);
   if(signal == 0 || slDist <= 0.0 || tpDist <= 0.0)
      return(true);

   return(ExecuteSlotOrder(idx, signal, slDist, tpDist, refATR, dt));
}

bool EvaluateCSPBCandidate(const int idx, const datetime curBarTime, SPendingEntry &outPe)
{
   MqlDateTime dt;
   if(!PassCommonSlotEntryGuards(idx, dt))
   {
      g_slots[idx].lastEvalBarTime = curBarTime;
      return(false);
   }

   double slDist = 0.0, tpDist = 0.0, refATR = 0.0, prio = 0.0;
   int signal = EvaluateSleeveSignal(idx, dt, curBarTime, slDist, tpDist, refATR, prio);
   if(signal == 0 || slDist <= 0.0 || tpDist <= 0.0)
   {
      g_slots[idx].lastEvalBarTime = curBarTime;
      return(false);
   }

   outPe.slotIdx  = idx;
   outPe.barTime  = curBarTime;
   outPe.priority = prio;
   outPe.signal   = signal;
   outPe.slDist   = slDist;
   outPe.tpDist   = tpDist;
   outPe.refATR   = refATR;
   return(true);
}

int CountTagPositions(const string tag)
{
   int count = 0;
   string prefix = StringSubstr(InpTradeComment + ":" + tag, 0, 30);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_COMMENT) == prefix) count++;
   }
   return(count);
}

bool PassesCurrencyCap(const string sym, const int maxPerCcy)
{
   if(maxPerCcy <= 0 || StringLen(sym) < 6) return(true);
   int bIdx = FindCcyIdx(StringSubstr(sym, 0, 3));
   int qIdx = FindCcyIdx(StringSubstr(sym, 3, 3));
   if(bIdx < 0 || qIdx < 0) return(true);
   return(CountCurrencyPositions(bIdx) < maxPerCcy && CountCurrencyPositions(qIdx) < maxPerCcy);
}

bool ExecuteCSPBCandidate(const int idx, const SPendingEntry &pe)
{
   MqlDateTime dt;
   if(!PassCommonSlotEntryGuards(idx, dt)) return(true);

   if(!PassesCurrencyCap(g_slots[idx].symbol, InpCSPBMaxPerCcy))
      return(true);
   return(ExecuteSlotOrder(idx, pe.signal, pe.slDist, pe.tpDist, pe.refATR, dt));
}

//+------------------------------------------------------------------+
//| Sleeve-Specific Closed-Bar Signal Evaluation                     |
//+------------------------------------------------------------------+
int EvaluateSleeveSignal(const int idx, const MqlDateTime &dt, const datetime curBarTime,
                         double &outSL, double &outTP, double &outRefATR, double &outPriority)
{
   outSL = 0.0; outTP = 0.0; outRefATR = 0.0; outPriority = 0.0;
   string sym = g_slots[idx].symbol;
   ENUM_AMR_SLEEVE slv = g_slots[idx].sleeve;

   // --- SLEEVE 1: XAUUSDm / Multi-Symbol WPR(10) + D1 EMA(50) Rebound ---
   if(slv == AMR_XAU_REBOUND)
   {
      if(InpXAUStartHour <= InpXAUEndHour)
      {
         if(dt.hour < InpXAUStartHour || dt.hour > InpXAUEndHour || dt.hour >= 22)
            return(0);
      }
      else
      {
         if((dt.hour < InpXAUStartHour && dt.hour > InpXAUEndHour) || dt.hour >= 22)
            return(0);
      }
      int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;
      if(InpXAUOnlyOnePerDay && g_slots[idx].lastTradeDayKey == dayKey)
         return(0);
      if(InpXAUMaxPerCcy > 0 && !PassesCurrencyCap(sym, InpXAUMaxPerCcy))
         return(0);

      int slopeShift = MathMax(1, InpXAUD1SlopeShift);
      double atr[], wpr[], adx[], e20[], e50[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(wpr, true);
      ArraySetAsSeries(adx, true); ArraySetAsSeries(e20, true); ArraySetAsSeries(e50, true);
      if(CopyBuffer(g_slots[idx].hH1ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH1WPR, 0, 0, 4, wpr) < 3 ||
         CopyBuffer(g_slots[idx].hH1ADX, 0, 0, 3, adx) < 2 ||
         CopyBuffer(g_slots[idx].hD1EMA20, 0, 0, 3, e20) < 2 ||
         CopyBuffer(g_slots[idx].hD1EMA50, 0, 0, slopeShift + 3, e50) < slopeShift + 2)
         return(0);

      double d1c = iClose(sym, PERIOD_D1, 1);
      double h1o1 = iOpen(sym, PERIOD_H1, 1);
      double h1c1 = iClose(sym, PERIOD_H1, 1);
      double a1 = atr[1];
      if(a1 <= 0.0 || d1c <= 0.0) return(0);
      if(InpXAUMinH1ADX > 0.0 && adx[1] < InpXAUMinH1ADX) return(0);
      if(InpXAUMaxH1ADX > 0.0 && adx[1] > InpXAUMaxH1ADX) return(0);
      g_slots[idx].lastATR = a1; outRefATR = a1;

      bool wprBuy  = InpXAURequireConfirmBar
                     ? ((wpr[1] < InpXAUWPRThreshold || wpr[2] < InpXAUWPRThreshold) && h1c1 > h1o1)
                     : (wpr[1] < InpXAUWPRThreshold);
      bool wprSell = InpXAURequireConfirmBar
                     ? ((wpr[1] > (-100.0 - InpXAUWPRThreshold) || wpr[2] > (-100.0 - InpXAUWPRThreshold)) && h1c1 < h1o1)
                     : (wpr[1] > (-100.0 - InpXAUWPRThreshold));
      bool ema20Bull = !InpXAUD1RequireEMA20Gt50 || (e20[1] > e50[1]);
      bool ema20Bear = !InpXAUD1RequireEMA20Gt50 || (e20[1] < e50[1]);

      if(g_slots[idx].allowLong && d1c > e50[1] && ema20Bull && e50[1] > e50[1 + slopeShift] && wprBuy)
      {
         outSL = InpXAUSLATRMult * a1; outTP = InpXAUTPATRMult * a1;
         return(1);
      }
      if(g_slots[idx].allowShort && d1c < e50[1] && ema20Bear && e50[1] < e50[1 + slopeShift] && wprSell)
      {
         outSL = InpXAUSLATRMult * a1; outTP = InpXAUTPATRMult * a1;
         return(-1);
      }
      return(0);
   }

   // --- SLEEVE 2: US30 / US500 / USTEC / JP225 D1 RSI(2) Pullback ---
   if(slv == AMR_IDX_D1)
   {
      if(dt.hour >= 22) return(0);
      if(InpIdxD1MaxPositions > 0 && CountTagPositions("IDX_D1") >= InpIdxD1MaxPositions)
         return(0);
      int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;
      if(g_slots[idx].lastTradeDayKey == dayKey) return(0);

      double atr[], e50[], e200[], rsi2[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(e50, true);
      ArraySetAsSeries(e200, true); ArraySetAsSeries(rsi2, true);
      if(CopyBuffer(g_slots[idx].hD1ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hD1EMA50, 0, 0, 8, e50) < 7 ||
         CopyBuffer(g_slots[idx].hD1EMA200, 0, 0, 3, e200) < 2 ||
         CopyBuffer(g_slots[idx].hD1RSI2, 0, 0, 3, rsi2) < 2)
         return(0);

      double d1c = iClose(sym, PERIOD_D1, 1);
      double a1 = atr[1];
      if(a1 <= 0.0 || d1c <= 0.0) return(0);
      g_slots[idx].lastATR = a1; outRefATR = a1;

      bool emaAlign = !InpIdxD1RequireEMA50Gt200 || (e50[1] > e200[1]);
      if(d1c > e200[1] && emaAlign && e50[1] > e50[6] && rsi2[1] < InpIdxD1RSI2Max)
      {
         outSL = InpIdxD1SLATRMult * a1; outTP = InpIdxD1TPATRMult * a1;
         return(1);
      }
      return(0);
   }

   // --- SLEEVE 3: D1 Wilder Vol-Gated Off-Session Mean Reversion ---
   if(slv == AMR_VOL_MR)
   {
      if(!g_allowedVolHours[dt.hour]) return(0);

      double mid[], up[], rsi14[];
      ArraySetAsSeries(mid, true); ArraySetAsSeries(up, true);
      ArraySetAsSeries(rsi14, true);
      if(CopyBuffer(g_slots[idx].hH1Bands, 0, 0, 3, mid) < 2 ||
         CopyBuffer(g_slots[idx].hH1Bands, 1, 0, 3, up) < 2 ||
         CopyBuffer(g_slots[idx].hH1RSI14, 0, 0, 3, rsi14) < 2)
         return(0);

      double d1c1 = 0.0, d1e20 = 0.0, da14 = 0.0, da100 = 0.0;
      if(!GetD1WilderStats(sym, d1c1, d1e20, da14, da100))
         return(0);

      double std1 = up[1] - mid[1];
      double h1c1 = iClose(sym, PERIOD_H1, 1);
      if(std1 <= 0.0 || h1c1 <= 0.0) return(0);

      if((da14 / da100) > InpVolMRMaxATRRatio)
         return(0);

      g_slots[idx].lastATR = da14; outRefATR = da14;
      double z1 = (h1c1 - mid[1]) / std1;

      if(z1 <= -InpVolMRMinZ && rsi14[1] <= InpVolMRRSILow)
      {
         if(!PassesCurrencyCap(sym, InpVolMRMaxPerCcy)) return(0);
         outSL = InpVolMRSLDATR * da14; outTP = outSL * InpVolMRTPRatio;
         return(1);
      }
      if(z1 >= InpVolMRMinZ && rsi14[1] >= InpVolMRRSIHigh)
      {
         if(!PassesCurrencyCap(sym, InpVolMRMaxPerCcy)) return(0);
         outSL = InpVolMRSLDATR * da14; outTP = outSL * InpVolMRTPRatio;
         return(-1);
      }
      return(0);
   }

   // --- SLEEVE 4: D1 Cross-Currency Strength Trend Pullback (H1 RSI14) ---
   if(slv == AMR_FX_CS_PB)
   {
      if(InpCSPBStartHour <= InpCSPBEndHour)
      {
         if(dt.hour < InpCSPBStartHour || dt.hour > InpCSPBEndHour) return(0);
      }
      else
      {
         if(dt.hour < InpCSPBStartHour && dt.hour > InpCSPBEndHour) return(0);
      }

      datetime h1Now = iTime(sym, PERIOD_H1, 0);
      if(h1Now == 0 || !RefreshD1CurrencyStrength(h1Now))
         return(0);

      int bIdx = FindCcyIdx(StringSubstr(sym, 0, 3));
      int qIdx = FindCcyIdx(StringSubstr(sym, 3, 3));
      if(bIdx < 0 || qIdx < 0) return(0);

      double diff = g_ccyD1Z[bIdx] - g_ccyD1Z[qIdx];
      int side = 0;
      if(diff >= InpCSPBMinStrengthDiff) side = 1;
      else if(diff <= -InpCSPBMinStrengthDiff) side = -1;
      if(side == 0) return(0);

      double rsi14[];
      ArraySetAsSeries(rsi14, true);
      if(CopyBuffer(g_slots[idx].hH1RSI14, 0, 0, 4, rsi14) < 3)
         return(0);

      double h1o1 = iOpen(sym, PERIOD_H1, 1);
      double h1c1 = iClose(sym, PERIOD_H1, 1);
      if(InpCSPBRequireConfirmBar)
      {
         if(side > 0 && !(h1c1 > h1o1 && (rsi14[1] <= InpCSPBRSI14Low || rsi14[2] <= InpCSPBRSI14Low))) return(0);
         if(side < 0 && !(h1c1 < h1o1 && (rsi14[1] >= InpCSPBRSI14High || rsi14[2] >= InpCSPBRSI14High))) return(0);
      }
      else
      {
         if(side > 0 && rsi14[1] > InpCSPBRSI14Low) return(0);
         if(side < 0 && rsi14[1] < InpCSPBRSI14High) return(0);
      }

      if(InpCSPBMinH1ADX > 0.0)
      {
         double adx[];
         ArraySetAsSeries(adx, true);
         if(CopyBuffer(g_slots[idx].hH1ADX, 0, 0, 3, adx) < 2 || adx[1] < InpCSPBMinH1ADX)
            return(0);
      }

      double swapPts = (side > 0) ? SymbolInfoDouble(sym, SYMBOL_SWAP_LONG)
                                  : SymbolInfoDouble(sym, SYMBOL_SWAP_SHORT);
      if(swapPts < InpCSPBMinSwapPts)
         return(0);

      double refATR = 0.0;
      if(InpCSPBUseH1ATR)
      {
         double h1a[];
         ArraySetAsSeries(h1a, true);
         if(CopyBuffer(g_slots[idx].hH1ATR, 0, 0, 3, h1a) < 2 || h1a[1] <= 0.0)
            return(0);
         refATR = h1a[1];
      }
      else
      {
         double d1c1 = 0.0, d1e20 = 0.0, da14 = 0.0, da100 = 0.0;
         if(!GetD1WilderStats(sym, d1c1, d1e20, da14, da100))
            return(0);
         refATR = da14;
      }

      g_slots[idx].lastATR = refATR; outRefATR = refATR;
      outPriority = MathAbs(diff);
      outSL = InpCSPBSLD1ATR * refATR;
      outTP = outSL * InpCSPBTPRatio;
      return(side);
   }

   // --- SLEEVE 5: Indices H4 RSI(2)/WPR Pullback (Strict TP > SL) ---
   if(slv == AMR_IDX_H4)
   {
      if(dt.hour >= 22) return(0);
      if(InpIdxH4MaxPositions > 0 && CountTagPositions("IDX_H4") >= InpIdxH4MaxPositions)
         return(0);

      double atr[], e50[], e200[], r2[], wpr[], adx[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(e50, true); ArraySetAsSeries(e200, true);
      ArraySetAsSeries(r2, true); ArraySetAsSeries(wpr, true); ArraySetAsSeries(adx, true);
      if(CopyBuffer(g_slots[idx].hH4ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH4EMA50, 0, 0, 8, e50) < 7 ||
         CopyBuffer(g_slots[idx].hH4EMA200, 0, 0, 3, e200) < 2 ||
         CopyBuffer(g_slots[idx].hH4RSI2, 0, 0, 4, r2) < 3 ||
         CopyBuffer(g_slots[idx].hH4WPR10, 0, 0, 4, wpr) < 3 ||
         CopyBuffer(g_slots[idx].hH4ADX, 0, 0, 3, adx) < 2)
         return(0);

      double h4o1 = iOpen(sym, PERIOD_H4, 1);
      double h4c1 = iClose(sym, PERIOD_H4, 1);
      double a1   = atr[1];
      if(a1 <= 0.0 || h4c1 <= 0.0) return(0);
      if(InpIdxH4MinADX > 0.0 && adx[1] < InpIdxH4MinADX) return(0);

      g_slots[idx].lastATR = a1; outRefATR = a1;

      bool os1 = (InpIdxH4RSI2Max > 0.0 && r2[1] < InpIdxH4RSI2Max) ||
                 (InpIdxH4WPRLevel < 0.0 && wpr[1] < InpIdxH4WPRLevel);
      bool os2 = (InpIdxH4RSI2Max > 0.0 && r2[2] < InpIdxH4RSI2Max) ||
                 (InpIdxH4WPRLevel < 0.0 && wpr[2] < InpIdxH4WPRLevel);
      bool longTrig = InpIdxH4RequireConfirm ? ((os1 || os2) && h4c1 > h4o1) : os1;

      if(g_slots[idx].allowLong && h4c1 > e50[1] && e50[1] > e200[1] && e50[1] > e50[6] && longTrig)
      {
         outSL = InpIdxH4SLATRMult * a1; outTP = InpIdxH4TPATRMult * a1;
         return(1);
      }

      if(g_slots[idx].allowShort)
      {
         bool ob1 = (InpIdxH4RSI2Max > 0.0 && r2[1] > (100.0 - InpIdxH4RSI2Max)) ||
                    (InpIdxH4WPRLevel < 0.0 && wpr[1] > (-100.0 - InpIdxH4WPRLevel));
         bool ob2 = (InpIdxH4RSI2Max > 0.0 && r2[2] > (100.0 - InpIdxH4RSI2Max)) ||
                    (InpIdxH4WPRLevel < 0.0 && wpr[2] > (-100.0 - InpIdxH4WPRLevel));
         bool shortTrig = InpIdxH4RequireConfirm ? ((ob1 || ob2) && h4c1 < h4o1) : ob1;

         if(h4c1 < e50[1] && e50[1] < e200[1] && e50[1] < e50[6] && shortTrig)
         {
            outSL = InpIdxH4SLATRMult * a1; outTP = InpIdxH4TPATRMult * a1;
            return(-1);
         }
      }
      return(0);
   }

   return(0);
}

//+------------------------------------------------------------------+
//| Position Lookup, Sizing & Accounting Helpers                     |
//+------------------------------------------------------------------+
ulong FindSlotPositionTicket(const string sym, const string commentTag)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if(PositionGetString(POSITION_COMMENT) == commentTag) return(tk);
   }
   return(0);
}

bool HasAnySymbolPosition(const string sym)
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
      if((ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber) count++;
   }
   return(count);
}

double CalculateSlotLotSize(const string sym, const double slDistPrice, const double riskPct)
{
   if(slDistPrice <= 0.0 || riskPct <= 0.0) return(0.0);
   double volMin  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0) return(0.0);

   double tickSize  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickValue <= 0.0) tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0.0 || tickValue <= 0.0) return(0.0);

   double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney   = equity * (riskPct / 100.0);
   double moneyPerLot = (slDistPrice / tickSize) * tickValue;
   if(moneyPerLot <= 0.0 || equity <= 0.0) return(0.0);

   double rawLots   = riskMoney / moneyPerLot;
   double cappedMax = MathMin(volMax, InpMaxLotSize);
   double stepped   = MathFloor(rawLots / volStep + 1e-9) * volStep;

   if(stepped < volMin)
   {
      double minLotRiskPct = ((volMin * moneyPerLot) / equity) * 100.0;
      if(minLotRiskPct <= InpMaxFallbackRiskPct) stepped = volMin;
      else return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep + 1e-9) * volStep;
   if(stepped < volMin) return(0.0);

   int digits = 0; double v = volStep;
   while(digits < 8 && MathAbs(v - MathRound(v)) > 1e-8) { v *= 10.0; digits++; }
   return(NormalizeDouble(stepped, digits));
}

bool IsDailyLossLimitHit(double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(InpMaxDailyLossPct <= 0.0) return(false);

   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime dayStart = StructToTime(dt);

   double realizedToday = 0.0;
   if(HistorySelect(dayStart, TimeCurrent() + 60))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0 || (ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
         long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
            realizedToday += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP)
                           + HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
      }
   }

   double floatingMagic = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      floatingMagic += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(bal <= 0.0) return(false);
   outDailyPnLPct = ((realizedToday + floatingMagic) / bal) * 100.0;
   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

double GetSpreadPips(const string sym, const double pipSz)
{
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || pipSz <= 0.0) return(0.0);
   return((ask - bid) / pipSz);
}

void UpdateHUD()
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   int openCnt = CountGlobalPositions();
   string hud = StringFormat(
      "=== ApexMultiRegime_EA v2.30 ===\nMagic: %I64u | Slots: %d | Open: %d/%d\nBalance: $%.2f | Equity: $%.2f\nState: %s",
      InpMagicNumber, g_slotCount, openCnt, InpMaxGlobalPositions, bal, eq,
      (g_dailyHalted ? "DAILY HALTED" : "ACTIVE")
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
