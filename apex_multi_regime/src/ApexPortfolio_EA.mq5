//+------------------------------------------------------------------+
//|                                            ApexPortfolio_EA.mq5  |
//|     Consolidated Multi-Asset TP > SL Portfolio Expert Advisor    |
//|   - Engine 1: FX H1 Trend Crossover & Pullback (EMA20/50/200+ADX)|
//|   - Engine 2: FX D1 Cross-Currency Strength + H1 Pullback        |
//|   - Engine 3: Gold XAUUSDm Dual-Window H1 Trend Pullback/Rebound |
//|   - Engine 4: Global Indices H4 RSI(2)/WPR Pullback              |
//|   - Engine 5: Pre-NY M15 Box -> NY Breakout (H1 Trend + ADX)     |
//|   - Strict TP > SL | 0 Partial Closes | Shared Ccy/Asset Caps    |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Lab"
#property version   "1.11"
#property strict

#include <Trade/Trade.mqh>
#include <BotBridge/BotBridge.mqh>

enum ENUM_AP_ENGINE
{
   AP_FX_TREND_PB = 0, // Engine 1: FX H1 Trend Cross + Pullback
   AP_FX_CS_PB    = 1, // Engine 2: FX D1 Currency Strength + H1 Pullback
   AP_GOLD_TREND  = 2, // Engine 3: Gold H1 Trend Pullback + NY-Close Rebound
   AP_IDX_H4_PB   = 3, // Engine 4: Indices H4 RSI(2)/WPR Pullback
   AP_NY_BREAKOUT = 4  // Engine 5: Pre-NY M15 Box Breakout
};

enum ENUM_AP_TREND_MODE
{
   AP_TREND_CROSS_ONLY = 0, // EMA 20/50 Crossover Only
   AP_TREND_PB_ONLY    = 1, // Trend Pullback Continuation Only
   AP_TREND_BOTH       = 2  // Both Crossover and Pullback Continuation
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Portfolio Controls & Shared Risk Caps ==="
input int                InpMaxGlobalPositions   = 8;      // Max Simultaneous Open Positions (This Magic)
input int                InpMaxPerCurrency       = 2;      // Max Concurrent FX Positions Per Currency (0=Off)
input int                InpMaxIdxPositions      = 2;      // Max Concurrent Index Positions Across Engines (0=Off)
input double             InpMaxDailyLossPct      = 2.50;   // Daily Loss Circuit Breaker (% Balance, 0=Off)
input double             InpMaxFallbackRiskPct   = 0.40;   // Max Allowed Risk % When Clamping Up to VolMin
input double             InpMaxLotSize           = 10.00;  // Max Lot Size Per Trade
input int                InpMaxSlippagePoints    = 20;     // Max Execution Slippage (Points)
input bool               InpAvoidFridayLateEntry = true;   // Block New Entries Late Friday
input int                InpFridayCutoffHour     = 17;     // Friday Cutoff Hour (GMT+0 Server)

input group "=== 2. Engine 1: FX H1 Trend Crossover & Pullback ==="
input bool               InpEnableFXTrend        = true;   // Enable Engine 1 (FX H1 Trend Cross/Pullback)
input string             InpFXTrendSymbols       = "USDJPYm,EURJPYm,GBPJPYm,AUDJPYm,CADJPYm,CHFJPYm,GBPUSDm,EURUSDm,AUDUSDm,NZDUSDm,USDCADm,USDCHFm,EURGBPm,EURAUDm"; // FX Trend Symbols CSV
input ENUM_AP_TREND_MODE InpFXTrendMode          = AP_TREND_BOTH; // Trigger Mode
input double             InpFXTrendRiskPct       = 0.20;   // Engine 1 Risk Per Trade (% Equity)
input bool               InpFXTrendUseSession    = true;   // Enable Session Window Filter (false=24h)
input int                InpFXTrendStartHour     = 7;      // Session Start Hour (GMT+0)
input int                InpFXTrendEndHour       = 19;     // Session End Hour (GMT+0, Inclusive)
input double             InpFXTrendMinADX        = 20.0;   // Min H1 ADX(14) Required
input bool               InpFXTrendRequireDI     = true;   // Require +DI > -DI (Long) / -DI > +DI (Short)
input bool               InpFXTrendRequireD1EMA  = true;   // Require D1 Close Aligned w/ D1 EMA(50)
input bool               InpFXTrendRequireFastSlope = false; // Require H1 EMA(20) Slope Aligned
input bool               InpFXTrendRequireRisingADX = false; // Require H1 ADX(14)[1] > ADX(14)[2]
input bool               InpFXTrendRequireH4Align = false;   // Require H4 Close > H4 EMA50 & H4 EMA20 > EMA50
input double             InpFXTrendWPRPullback   = -65.0;  // Optional WPR(10)[2] Pullback Assist (< -65 / > -35)
input int                InpFXTrendCooldownBars  = 6;      // Min H1 Bars Between Trades on Same Symbol
input double             InpFXTrendSLATR         = 1.50;   // SL Distance (x H1 ATR14)
input double             InpFXTrendTPATR         = 2.85;   // TP Distance (x H1 ATR14, >=1.90R)
input double             InpFXTrendMaxSpreadSL   = 12.0;   // Max Entry Spread (% of SL)

input group "=== 3. Engine 2: FX D1 Currency Strength + H1 Pullback ==="
input bool               InpEnableFXCSPB         = true;   // Enable Engine 2 (D1 Currency Strength Pullback)
input string             InpCSPBTradeSymbols     = "AUDCADm,AUDCHFm,AUDJPYm,AUDNZDm,AUDUSDm,CADCHFm,CHFJPYm,EURAUDm,EURCADm,EURGBPm,EURJPYm,EURUSDm,GBPJPYm,GBPUSDm,NZDCADm,NZDCHFm,NZDUSDm,USDCADm,USDCHFm,USDJPYm"; // CS-PB Trade Symbols CSV
input string             InpCSPBAll26CSV         = "AUDCADm,AUDCHFm,AUDJPYm,AUDNZDm,AUDUSDm,CADCHFm,CADJPYm,CHFJPYm,EURAUDm,EURCADm,EURCHFm,EURGBPm,EURJPYm,EURUSDm,GBPAUDm,GBPCADm,GBPCHFm,GBPJPYm,GBPUSDm,NZDCADm,NZDCHFm,NZDJPYm,NZDUSDm,USDCADm,USDCHFm,USDJPYm"; // 26-Pair Strength Feed Universe
input double             InpCSPBRiskPct          = 0.20;   // Engine 2 Risk Per Trade (% Equity)
input int                InpCSPBStartHour        = 6;      // Session Start Hour (GMT+0)
input int                InpCSPBEndHour          = 19;     // Session End Hour (GMT+0, Inclusive)
input double             InpCSPBMinDiff          = 1.25;   // Min |D1 CS[Base] - CS[Quote]| (>=)
input double             InpCSPBRSI14Low         = 35.0;   // H1 RSI(14) Oversold for Longs (<=)
input double             InpCSPBRSI14High        = 65.0;   // H1 RSI(14) Overbought for Shorts (>=)
input double             InpCSPBMinADX           = 18.0;   // Min H1 ADX(14) Required (0=Off)
input double             InpCSPBMinSwapPts       = -6.0;   // Min Allowed Swap Points (>=)
input double             InpCSPBSLH1ATR          = 1.80;   // SL Distance (x H1 ATR14)
input double             InpCSPBTPH1ATR          = 3.24;   // TP Distance (x H1 ATR14, 1.80R)
input double             InpCSPBMaxSpreadSL      = 10.0;   // Max Entry Spread (% of SL)

input group "=== 4. Engine 3: Gold XAUUSDm H1 Trend & NY-Close Rebound ==="
input bool               InpEnableGold           = true;   // Enable Engine 3 (Gold TP > SL)
input string             InpGoldSymbol           = "XAUUSDm"; // Gold Symbol
input double             InpGoldRiskPct          = 0.22;   // Engine 3 Risk Per Trade (% Equity)
input bool               InpGoldAllowShort       = true;   // Allow Short When D1 < EMA50 & Falling
input bool               InpGoldUseNYCloseWindow = true;   // Enable NY-Close Rebound Window
input int                InpGoldNYStartHour      = 19;     // NY-Close Window Start Hour (GMT+0)
input int                InpGoldNYEndHour        = 21;     // NY-Close Window End Hour (GMT+0, Inclusive)
input bool               InpGoldRequireD1EMA20Gt50 = false; // Require D1 EMA(20) Aligned w/ D1 EMA(50)
input bool               InpGoldUseDayPullback   = true;   // Enable 07-18 UTC Trend Pullback w/ Confirm
input double             InpGoldWPRThresh        = -78.0;  // H1 WPR(10) Threshold (< -78 / > -22)
input double             InpGoldDayMinADX        = 18.0;   // Min H1 ADX(14) for 07-18 UTC Pullback
input double             InpGoldMaxH1ADX         = 0.0;    // Max Allowed H1 ADX(14) (0=Off)
input double             InpGoldSLH1ATR          = 1.60;   // Gold SL Distance (x H1 ATR14)
input double             InpGoldTPH1ATR          = 2.88;   // Gold TP Distance (x H1 ATR14, 1.80R)
input double             InpGoldMaxSpreadSL      = 25.0;   // Max Entry Spread (% of SL)

input group "=== 5. Engine 4: Indices H4 RSI(2)/WPR Pullback ==="
input bool               InpEnableIdxH4          = true;   // Enable Engine 4 (Indices H4 Pullback)
input string             InpIdxH4Symbols         = "JP225m,US30m,US500m,USTECm,DE40m"; // Indices H4 CSV
input double             InpIdxH4RiskPct         = 0.20;   // Engine 4 Risk Per Trade (% Equity)
input bool               InpIdxH4AllowShorts     = false;  // Allow Short Pullbacks in H4 Downtrend
input double             InpIdxH4RSI2Max         = 12.0;   // H4 RSI(2) Threshold (<, 0=Off)
input double             InpIdxH4WPRLevel        = -85.0;  // H4 WPR(10) Threshold (<, 0=Off)
input bool               InpIdxH4RequireConfirm  = true;   // Require H4 Reversal Close (Close[1] vs Open[1])
input double             InpIdxH4MinADX          = 18.0;   // Min H4 ADX(14) Required (0=Off)
input double             InpIdxH4SLATR           = 1.60;   // Indices H4 SL (x H4 ATR14)
input double             InpIdxH4TPATR           = 2.88;   // Indices H4 TP (x H4 ATR14, 1.80R)
input double             InpIdxH4MaxSpreadSL     = 20.0;   // Max Entry Spread (% of SL)

input group "=== 6. Engine 5: Pre-NY M15 Box -> NY Breakout ==="
input bool               InpEnableNYBreakout     = true;   // Enable Engine 5 (M15 Pre-NY Breakout)
input string             InpBrkSymbols           = "USTECm,US30m,JP225m,DE40m,XAUUSDm,GBPJPYm,EURJPYm,USDJPYm"; // Breakout Symbols CSV
input double             InpBrkRiskPct           = 0.20;   // Engine 5 Risk Per Trade (% Equity)
input int                InpBrkBoxStartHour      = 8;      // Box Start Hour (GMT+0)
input int                InpBrkBoxEndHour        = 13;     // Box End Hour / Breakout Start (GMT+0)
input int                InpBrkCutoffHour        = 18;     // Breakout Entry Cutoff Hour (GMT+0, Exclusive)
input double             InpBrkMinRangeH1ATR     = 0.45;   // Min Box Height (x H1 ATR14)
input double             InpBrkMaxRangeH1ATR     = 2.60;   // Max Box Height (x H1 ATR14)
input double             InpBrkMinBodyM15ATR     = 0.30;   // Min Breakout Candle Body (x M15 ATR14)
input double             InpBrkMaxOvershootBox   = 0.60;   // Max Close Overshoot Beyond Box (x Box Height)
input double             InpBrkMinH1ADX          = 20.0;   // Min H1 ADX(14) Required (0=Off)
input double             InpBrkSLM15ATR          = 2.20;   // SL Distance (x M15 ATR14)
input double             InpBrkTPRatio           = 2.00;   // TP : SL Ratio (Strict TP > SL)
input double             InpBrkMaxSpreadSL       = 15.0;   // Max Entry Spread (% of SL)

input group "=== 7. Safety Lock, Identification & Tester Output ==="
input bool               InpAllowLiveTrading     = false;  // SAFETY LOCK: Must be true on Real Accounts
input ulong              InpMagicNumber          = 750700; // Unique Magic Number
input string             InpTradeComment         = "ApPort"; // Comment Prefix
input bool               InpShowChartHUD         = true;   // Show On-Chart HUD
input string             InpTesterEquityFile     = "ap_port_equity.csv"; // Strategy Tester Equity CSV

//+------------------------------------------------------------------+
//| Structures & Globals                                             |
//+------------------------------------------------------------------+
struct SApSlot
{
   ENUM_AP_ENGINE    engine;
   ENUM_TIMEFRAMES   evalTF;
   string            symbol;
   string            tag;
   string            commentTag;
   bool              isFX;
   bool              isIndex;
   bool              isGold;
   double            riskPct;
   double            maxSpreadSLPct;
   double            pipSize;
   int               digits;
   double            point;

   int               hM15ATR;
   int               hH1ATR;
   int               hH1EMA20;
   int               hH1EMA50;
   int               hH1EMA200;
   int               hH1ADX;
   int               hH1WPR10;
   int               hH1RSI14;
   int               hH4ATR;
   int               hH4EMA20;
   int               hH4EMA50;
   int               hH4EMA200;
   int               hH4RSI2;
   int               hH4WPR10;
   int               hH4ADX;
   int               hD1EMA20;
   int               hD1EMA50;

   datetime          lastEvalBarTime;
   datetime          lastEntryBarTime;
   int               lastTradeDayKey;
   double            lastATR;
};

struct SCsFeed
{
   string symbol;
   int    baseCcy;
   int    quoteCcy;
};

struct SPendingCS
{
   int      slotIdx;
   datetime barTime;
   double   priority;
   int      signal;
   double   slDist;
   double   tpDist;
};

CTrade     g_trade;
SApSlot    g_slots[];
int        g_slotCount     = 0;
SCsFeed    g_csFeeds[];
int        g_csFeedCount   = 0;
bool       g_dailyHalted   = false;
datetime   g_lastHudTime   = 0;
int        g_eqCsvHandle   = INVALID_HANDLE;
datetime   g_lastEqBarTime = 0;

datetime   g_lastCsH1Time  = 0;
double     g_ccyD1Z[8];
string     g_ccyNames[8]   = {"USD","EUR","GBP","JPY","CHF","CAD","AUD","NZD"};

int FindCcyIdx(const string ccy)
{
   for(int i = 0; i < 8; i++)
      if(g_ccyNames[i] == ccy) return(i);
   return(-1);
}

bool IsFXSymbol(const string sym)
{
   if(StringLen(sym) < 6) return(false);
   return(FindCcyIdx(StringSubstr(sym, 0, 3)) >= 0 && FindCcyIdx(StringSubstr(sym, 3, 3)) >= 0);
}

bool IsIndexSymbol(const string sym)
{
   return(StringFind(sym, "US30") >= 0 || StringFind(sym, "US500") >= 0 ||
          StringFind(sym, "USTEC") >= 0 || StringFind(sym, "JP225") >= 0 ||
          StringFind(sym, "DE30") >= 0 || StringFind(sym, "DE40") >= 0 ||
          StringFind(sym, "UK100") >= 0 || StringFind(sym, "AUS200") >= 0 ||
          StringFind(sym, "FR40") >= 0 || StringFind(sym, "STOXX50") >= 0);
}

bool IsGoldSymbol(const string sym)
{
   return(StringFind(sym, "XAU") >= 0);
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
      ReleaseHandleSafe(g_slots[i].hM15ATR);
      ReleaseHandleSafe(g_slots[i].hH1ATR);
      ReleaseHandleSafe(g_slots[i].hH1EMA20);
      ReleaseHandleSafe(g_slots[i].hH1EMA50);
      ReleaseHandleSafe(g_slots[i].hH1EMA200);
      ReleaseHandleSafe(g_slots[i].hH1ADX);
      ReleaseHandleSafe(g_slots[i].hH1WPR10);
      ReleaseHandleSafe(g_slots[i].hH1RSI14);
      ReleaseHandleSafe(g_slots[i].hH4ATR);
      ReleaseHandleSafe(g_slots[i].hH4EMA20);
      ReleaseHandleSafe(g_slots[i].hH4EMA50);
      ReleaseHandleSafe(g_slots[i].hH4EMA200);
      ReleaseHandleSafe(g_slots[i].hH4RSI2);
      ReleaseHandleSafe(g_slots[i].hH4WPR10);
      ReleaseHandleSafe(g_slots[i].hH4ADX);
      ReleaseHandleSafe(g_slots[i].hD1EMA20);
      ReleaseHandleSafe(g_slots[i].hD1EMA50);
   }
   ArrayResize(g_slots, 0);
   g_slotCount = 0;
   ArrayResize(g_csFeeds, 0);
   g_csFeedCount = 0;
}

bool AddApSlot(const ENUM_AP_ENGINE engine, const ENUM_TIMEFRAMES evalTF,
               const string rawSym, const string tag, const double riskPct,
               const double maxSpreadSLPct)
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

   SApSlot s;
   s.engine           = engine;
   s.evalTF           = evalTF;
   s.symbol           = sym;
   s.tag              = tag;
   s.commentTag       = StringSubstr(InpTradeComment + ":" + tag, 0, 30);
   s.isFX             = IsFXSymbol(sym);
   s.isIndex          = IsIndexSymbol(sym);
   s.isGold           = IsGoldSymbol(sym);
   s.riskPct          = riskPct;
   s.maxSpreadSLPct   = maxSpreadSLPct;
   s.pipSize          = BotBridge_PipSize(sym);
   s.digits           = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   s.point            = SymbolInfoDouble(sym, SYMBOL_POINT);

   s.hM15ATR = INVALID_HANDLE;
   s.hH1ATR = INVALID_HANDLE; s.hH1EMA20 = INVALID_HANDLE; s.hH1EMA50 = INVALID_HANDLE;
   s.hH1EMA200 = INVALID_HANDLE; s.hH1ADX = INVALID_HANDLE; s.hH1WPR10 = INVALID_HANDLE; s.hH1RSI14 = INVALID_HANDLE;
   s.hH4ATR = INVALID_HANDLE; s.hH4EMA20 = INVALID_HANDLE; s.hH4EMA50 = INVALID_HANDLE; s.hH4EMA200 = INVALID_HANDLE;
   s.hH4RSI2 = INVALID_HANDLE; s.hH4WPR10 = INVALID_HANDLE; s.hH4ADX = INVALID_HANDLE;
   s.hD1EMA20 = INVALID_HANDLE; s.hD1EMA50 = INVALID_HANDLE;

   s.lastEvalBarTime  = 0;
   s.lastEntryBarTime = 0;
   s.lastTradeDayKey  = 0;
   s.lastATR          = 0.0;

   bool ok = true;
   if(engine == AP_FX_TREND_PB)
   {
      s.hH1ATR    = iATR(sym, PERIOD_H1, 14);
      s.hH1EMA20  = iMA(sym, PERIOD_H1, 20, 0, MODE_EMA, PRICE_CLOSE);
      s.hH1EMA50  = iMA(sym, PERIOD_H1, 50, 0, MODE_EMA, PRICE_CLOSE);
      s.hH1EMA200 = iMA(sym, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
      s.hH1ADX    = iADX(sym, PERIOD_H1, 14);
      s.hH1WPR10  = iWPR(sym, PERIOD_H1, 10);
      s.hH4EMA20  = iMA(sym, PERIOD_H4, 20, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4EMA50  = iMA(sym, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1EMA50  = iMA(sym, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE);
      ok = (s.hH1ATR != INVALID_HANDLE && s.hH1EMA20 != INVALID_HANDLE &&
            s.hH1EMA50 != INVALID_HANDLE && s.hH1EMA200 != INVALID_HANDLE &&
            s.hH1ADX != INVALID_HANDLE && s.hH1WPR10 != INVALID_HANDLE &&
            s.hH4EMA20 != INVALID_HANDLE && s.hH4EMA50 != INVALID_HANDLE &&
            s.hD1EMA50 != INVALID_HANDLE);
   }
   else if(engine == AP_FX_CS_PB)
   {
      s.hH1ATR   = iATR(sym, PERIOD_H1, 14);
      s.hH1RSI14 = iRSI(sym, PERIOD_H1, 14, PRICE_CLOSE);
      s.hH1ADX   = iADX(sym, PERIOD_H1, 14);
      ok = (s.hH1ATR != INVALID_HANDLE && s.hH1RSI14 != INVALID_HANDLE && s.hH1ADX != INVALID_HANDLE);
   }
   else if(engine == AP_GOLD_TREND)
   {
      s.hH1ATR    = iATR(sym, PERIOD_H1, 14);
      s.hH1WPR10  = iWPR(sym, PERIOD_H1, 10);
      s.hH1EMA200 = iMA(sym, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
      s.hH1ADX    = iADX(sym, PERIOD_H1, 14);
      s.hD1EMA20  = iMA(sym, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1EMA50  = iMA(sym, PERIOD_D1, 50, 0, MODE_EMA, PRICE_CLOSE);
      ok = (s.hH1ATR != INVALID_HANDLE && s.hH1WPR10 != INVALID_HANDLE &&
            s.hH1EMA200 != INVALID_HANDLE && s.hH1ADX != INVALID_HANDLE &&
            s.hD1EMA20 != INVALID_HANDLE && s.hD1EMA50 != INVALID_HANDLE);
   }
   else if(engine == AP_IDX_H4_PB)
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
   else if(engine == AP_NY_BREAKOUT)
   {
      s.hM15ATR   = iATR(sym, PERIOD_M15, 14);
      s.hH1ATR    = iATR(sym, PERIOD_H1, 14);
      s.hH1EMA200 = iMA(sym, PERIOD_H1, 200, 0, MODE_EMA, PRICE_CLOSE);
      s.hH1ADX    = iADX(sym, PERIOD_H1, 14);
      ok = (s.hM15ATR != INVALID_HANDLE && s.hH1ATR != INVALID_HANDLE &&
            s.hH1EMA200 != INVALID_HANDLE && s.hH1ADX != INVALID_HANDLE);
   }

   if(!ok)
   {
      ReleaseHandleSafe(s.hM15ATR);
      ReleaseHandleSafe(s.hH1ATR); ReleaseHandleSafe(s.hH1EMA20); ReleaseHandleSafe(s.hH1EMA50);
      ReleaseHandleSafe(s.hH1EMA200); ReleaseHandleSafe(s.hH1ADX); ReleaseHandleSafe(s.hH1WPR10); ReleaseHandleSafe(s.hH1RSI14);
      ReleaseHandleSafe(s.hH4ATR); ReleaseHandleSafe(s.hH4EMA20); ReleaseHandleSafe(s.hH4EMA50); ReleaseHandleSafe(s.hH4EMA200);
      ReleaseHandleSafe(s.hH4RSI2); ReleaseHandleSafe(s.hH4WPR10); ReleaseHandleSafe(s.hH4ADX);
      ReleaseHandleSafe(s.hD1EMA20); ReleaseHandleSafe(s.hD1EMA50);
      PrintFormat("[INIT WARN] %s/%s: Indicator handle failed (err=%d) — skipping.", tag, sym, GetLastError());
      return(false);
   }

   ArrayResize(g_slots, g_slotCount + 1);
   g_slots[g_slotCount] = s;
   g_slotCount++;
   return(true);
}

void AddCSVSlots(const ENUM_AP_ENGINE engine, const ENUM_TIMEFRAMES evalTF,
                 const string csv, const string tag, const double riskPct,
                 const double maxSpreadSLPct)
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
         if(g_slots[j].engine == engine && g_slots[j].symbol == sym) { dup = true; break; }
      if(!dup)
         AddApSlot(engine, evalTF, sym, tag, riskPct, maxSpreadSLPct);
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

bool GetD1WilderEMA20ATR14(const string sym, double &outClose1, double &outEMA20, double &outATR14)
{
   outClose1 = 0.0; outEMA20 = 0.0; outATR14 = 0.0;
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(sym, PERIOD_D1, 1, 200, rates);
   if(copied < 60) return(false);

   int oldest = copied - 1;
   double ema20 = rates[oldest].close;
   double kEma  = 2.0 / 21.0;
   double tr0   = rates[oldest].high - rates[oldest].low;
   double atr14 = tr0, sum14 = tr0;

   for(int idx = 1; idx < copied; idx++)
   {
      int k = oldest - idx;
      ema20 = rates[k].close * kEma + ema20 * (1.0 - kEma);
      double tr = MathMax(rates[k].high - rates[k].low,
                          MathMax(MathAbs(rates[k].high - rates[k + 1].close),
                                  MathAbs(rates[k].low  - rates[k + 1].close)));
      if(idx < 14) { sum14 += tr; atr14 = sum14 / (double)(idx + 1); }
      else         { atr14 = (atr14 * 13.0 + tr) / 14.0; }
   }
   outClose1 = rates[0].close;
   outEMA20  = ema20;
   outATR14  = atr14;
   return(outClose1 > 0.0 && outATR14 > 0.0);
}

bool RefreshD1CurrencyStrength(const datetime h1BarTime)
{
   if(h1BarTime == g_lastCsH1Time && g_lastCsH1Time != 0)
      return(true);

   double csum[8]; int ccnt[8];
   for(int c = 0; c < 8; c++) { csum[c] = 0.0; ccnt[c] = 0; g_ccyD1Z[c] = 0.0; }

   int validPairs = 0;
   for(int i = 0; i < g_csFeedCount; i++)
   {
      double d1c1 = 0.0, d1e20 = 0.0, d1a14 = 0.0;
      if(!GetD1WilderEMA20ATR14(g_csFeeds[i].symbol, d1c1, d1e20, d1a14))
         continue;
      double z20 = (d1c1 - d1e20) / d1a14;
      csum[g_csFeeds[i].baseCcy]  += z20; ccnt[g_csFeeds[i].baseCcy]++;
      csum[g_csFeeds[i].quoteCcy] -= z20; ccnt[g_csFeeds[i].quoteCcy]++;
      validPairs++;
   }
   if(validPairs < 20) return(false);

   for(int c = 0; c < 8; c++)
      if(ccnt[c] > 0) g_ccyD1Z[c] = csum[c] / (double)ccnt[c];

   g_lastCsH1Time = h1BarTime;
   return(true);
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

   ArrayResize(g_slots, 0);
   g_slotCount = 0;

   if(InpEnableFXTrend)
      AddCSVSlots(AP_FX_TREND_PB, PERIOD_H1, InpFXTrendSymbols, "AP_FXTR",
                  InpFXTrendRiskPct, InpFXTrendMaxSpreadSL);

   if(InpEnableFXCSPB)
   {
      InitCsFeeds();
      AddCSVSlots(AP_FX_CS_PB, PERIOD_H1, InpCSPBTradeSymbols, "AP_CSPB",
                  InpCSPBRiskPct, InpCSPBMaxSpreadSL);
   }

   if(InpEnableGold)
      AddApSlot(AP_GOLD_TREND, PERIOD_H1, InpGoldSymbol, "AP_GOLD",
                InpGoldRiskPct, InpGoldMaxSpreadSL);

   if(InpEnableIdxH4)
      AddCSVSlots(AP_IDX_H4_PB, PERIOD_H4, InpIdxH4Symbols, "AP_IDXH4",
                  InpIdxH4RiskPct, InpIdxH4MaxSpreadSL);

   if(InpEnableNYBreakout)
      AddCSVSlots(AP_NY_BREAKOUT, PERIOD_M15, InpBrkSymbols, "AP_BRK",
                  InpBrkRiskPct, InpBrkMaxSpreadSL);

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
   PrintFormat("[INIT OK] ApexPortfolio_EA v1.11 | Slots=%d | Feeds=%d | Magic=%I64u",
               g_slotCount, g_csFeedCount, InpMagicNumber);

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "ApexPortfolio_EA", _Symbol, PERIOD_CURRENT,
                       "ACTIVE", InpTradeComment, GetSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "ApexPortfolio_EA", _Symbol, PERIOD_CURRENT,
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
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "ApexPortfolio_EA", _Symbol, PERIOD_CURRENT,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
}

//+------------------------------------------------------------------+
//| Main Processing                                                  |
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

   SPendingCS pendingCS[];
   int pendCount = 0;

   for(int i = 0; i < g_slotCount; i++)
   {
      string sym = g_slots[i].symbol;
      ENUM_TIMEFRAMES tf = g_slots[i].evalTF;
      if(Bars(sym, PERIOD_H1) < 210 || Bars(sym, PERIOD_D1) < 80)
         continue;
      if(tf == PERIOD_H4 && Bars(sym, PERIOD_H4) < 210)
         continue;
      if(InpFXTrendRequireH4Align && g_slots[i].engine == AP_FX_TREND_PB && Bars(sym, PERIOD_H4) < 60)
         continue;
      if(tf == PERIOD_M15 && Bars(sym, PERIOD_M15) < 210)
         continue;

      datetime barTime = iTime(sym, tf, 0);
      if(barTime == 0) continue;
      if(g_slots[i].lastEvalBarTime == 0)
      {
         g_slots[i].lastEvalBarTime = barTime;
         continue;
      }

      if(barTime != g_slots[i].lastEvalBarTime)
      {
         if(g_slots[i].engine == AP_FX_CS_PB)
         {
            SPendingCS pe;
            if(EvaluateCSCandidate(i, barTime, pe))
            {
               ArrayResize(pendingCS, pendCount + 1);
               pendingCS[pendCount] = pe;
               pendCount++;
            }
            else if((TimeCurrent() - barTime) >= 1200)
               g_slots[i].lastEvalBarTime = barTime;
         }
         else
         {
            bool done = EvaluateAndTradeSlot(i, barTime);
            if(done || (TimeCurrent() - barTime) >= 1200)
               g_slots[i].lastEvalBarTime = barTime;
         }
         g_lastHudTime = 0;
      }
   }

   if(pendCount > 0)
   {
      for(int a = 0; a < pendCount - 1; a++)
         for(int b = a + 1; b < pendCount; b++)
            if(pendingCS[b].priority > pendingCS[a].priority)
            {
               SPendingCS tmp = pendingCS[a];
               pendingCS[a] = pendingCS[b];
               pendingCS[b] = tmp;
            }

      for(int p = 0; p < pendCount; p++)
      {
         int idx = pendingCS[p].slotIdx;
         bool execDone = ExecuteCSCandidate(idx, pendingCS[p]);
         if(execDone || (TimeCurrent() - pendingCS[p].barTime) >= 1200)
            g_slots[idx].lastEvalBarTime = pendingCS[p].barTime;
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
      BotBridge_Heartbeat(InpMagicNumber, "ApexPortfolio_EA", _Symbol, PERIOD_CURRENT,
                          (g_dailyHalted ? "HALTED" : "ACTIVE"), InpTradeComment,
                          GetSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), atr0);
   }
}

//+------------------------------------------------------------------+
//| Shared Entry Guards & Order Execution                            |
//+------------------------------------------------------------------+
bool InHourWindow(const int hour, const int startH, const int endH)
{
   if(startH <= endH) return(hour >= startH && hour <= endH);
   return(hour >= startH || hour <= endH);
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
      if(!IsFXSymbol(psym)) continue;
      if(StringSubstr(psym, 0, 3) == code || StringSubstr(psym, 3, 3) == code)
         count++;
   }
   return(count);
}

bool PassesCurrencyCap(const string sym)
{
   if(InpMaxPerCurrency <= 0 || !IsFXSymbol(sym)) return(true);
   int bIdx = FindCcyIdx(StringSubstr(sym, 0, 3));
   int qIdx = FindCcyIdx(StringSubstr(sym, 3, 3));
   if(bIdx < 0 || qIdx < 0) return(true);
   return(CountCurrencyPositions(bIdx) < InpMaxPerCurrency &&
          CountCurrencyPositions(qIdx) < InpMaxPerCurrency);
}

int CountIndexPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(IsIndexSymbol(PositionGetString(POSITION_SYMBOL))) count++;
   }
   return(count);
}

bool PassCommonSlotEntryGuards(const int idx, MqlDateTime &outDt)
{
   string sym = g_slots[idx].symbol;
   if(HasAnySymbolPosition(sym)) return(false);
   if(BotBridge_IsPaused(InpMagicNumber)) return(false);

   TimeToStruct(TimeCurrent(), outDt);
   if(outDt.day_of_week == 0 || outDt.day_of_week == 6) return(false);
   if(InpAvoidFridayLateEntry && outDt.day_of_week == 5 && outDt.hour >= InpFridayCutoffHour)
      return(false);

   if(InpMaxGlobalPositions > 0 && CountGlobalPositions() >= InpMaxGlobalPositions)
      return(false);
   if(g_slots[idx].isFX && !PassesCurrencyCap(sym))
      return(false);
   if(g_slots[idx].isIndex && InpMaxIdxPositions > 0 && CountIndexPositions() >= InpMaxIdxPositions)
      return(false);

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct)) { g_dailyHalted = true; return(false); }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return(false);
   return(true);
}

bool ExecuteSlotOrder(const int idx, const int signal, const double slDist,
                      const double tpDist, const MqlDateTime &dt, const datetime curBarTime)
{
   string sym  = g_slots[idx].symbol;
   string cTag = g_slots[idx].commentTag;

   if(tpDist <= slDist) return(true); // Enforce strict TP > SL invariant
   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   datetime lastQuoteTime = (datetime)SymbolInfoInteger(sym, SYMBOL_TIME);
   if(lastQuoteTime > 0 && (TimeCurrent() - lastQuoteTime) > 300)
      return(false);

   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid) return(false);

   double spreadPx = ask - bid;
   if(g_slots[idx].maxSpreadSLPct > 0.0 && ((spreadPx / slDist) * 100.0 > g_slots[idx].maxSpreadSLPct))
      return(true);

   double minStop = (double)(SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL) + 2) * g_slots[idx].point;
   if(slDist < minStop || tpDist < minStop)
      return(true);

   double lots = CalculateSlotLotSize(sym, slDist, g_slots[idx].riskPct);
   if(lots <= 0.0) return(true);

   double entryPrice = (signal > 0) ? ask : bid;
   ENUM_ORDER_TYPE orderType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double marginReq = 0.0;
   if(!OrderCalcMargin(orderType, sym, lots, entryPrice, marginReq))
      return(false);
   if(marginReq > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85)
      return(true);

   int digits = g_slots[idx].digits;
   double sl = NormalizeDouble(entryPrice - signal * slDist, digits);
   double tp = NormalizeDouble(entryPrice + signal * tpDist, digits);

   g_trade.SetTypeFillingBySymbol(sym);
   bool ok = (signal > 0)
             ? g_trade.Buy(lots, sym, entryPrice, sl, tp, cTag)
             : g_trade.Sell(lots, sym, entryPrice, sl, tp, cTag);

   if(ok)
   {
      g_slots[idx].lastTradeDayKey  = dt.year * 10000 + dt.mon * 100 + dt.day;
      g_slots[idx].lastEntryBarTime = curBarTime;

      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      string dirStr = (signal > 0) ? "BUY" : "SELL";
      double spPips = (g_slots[idx].pipSize > 0.0) ? (spreadPx / g_slots[idx].pipSize) : 0.0;

      PrintFormat("[AP OK] %s %s %.2f %s @ %.*f | SL=%.*f TP=%.*f (RR=%.2f)",
                  g_slots[idx].tag, dirStr, lots, sym, digits, fillP, digits, sl, digits, tp, tpDist / slDist);

      BotBridge_LogTradeOpen(InpMagicNumber, "ApexPortfolio_EA", sym, g_slots[idx].evalTF, tk,
                             dirStr, lots, entryPrice, fillP, sl, tp,
                             spPips, g_slots[idx].lastATR, cTag,
                             StringFormat("{\"engine\":\"%s\",\"rr\":%.2f}", g_slots[idx].tag, tpDist / slDist),
                             g_slots[idx].pipSize);
      return(true);
   }
   uint rc = g_trade.ResultRetcode();
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
      return(false);
   PrintFormat("[AP FAIL] %s %s %.2f %s | rc=%u (%s)",
               g_slots[idx].tag, (signal > 0 ? "BUY" : "SELL"), lots, sym, rc, g_trade.ResultRetcodeDescription());
   return(true);
}

bool EvaluateAndTradeSlot(const int idx, const datetime curBarTime)
{
   MqlDateTime dt;
   if(!PassCommonSlotEntryGuards(idx, dt)) return(true);

   double slDist = 0.0, tpDist = 0.0, prio = 0.0;
   int signal = EvaluateEngineSignal(idx, dt, curBarTime, slDist, tpDist, prio);
   if(signal == 0 || slDist <= 0.0 || tpDist <= slDist)
      return(true);

   return(ExecuteSlotOrder(idx, signal, slDist, tpDist, dt, curBarTime));
}

bool EvaluateCSCandidate(const int idx, const datetime curBarTime, SPendingCS &outPe)
{
   MqlDateTime dt;
   if(!PassCommonSlotEntryGuards(idx, dt))
   {
      g_slots[idx].lastEvalBarTime = curBarTime;
      return(false);
   }

   double slDist = 0.0, tpDist = 0.0, prio = 0.0;
   int signal = EvaluateEngineSignal(idx, dt, curBarTime, slDist, tpDist, prio);
   if(signal == 0 || slDist <= 0.0 || tpDist <= slDist)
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
   return(true);
}

bool ExecuteCSCandidate(const int idx, const SPendingCS &pe)
{
   MqlDateTime dt;
   if(!PassCommonSlotEntryGuards(idx, dt)) return(true);
   return(ExecuteSlotOrder(idx, pe.signal, pe.slDist, pe.tpDist, dt, pe.barTime));
}

//+------------------------------------------------------------------+
//| Engine Signal Evaluators (Strictly Closed Bars)                  |
//+------------------------------------------------------------------+
int EvaluateEngineSignal(const int idx, const MqlDateTime &dt, const datetime curBarTime,
                         double &outSL, double &outTP, double &outPriority)
{
   outSL = 0.0; outTP = 0.0; outPriority = 0.0;
   string sym = g_slots[idx].symbol;
   ENUM_AP_ENGINE eng = g_slots[idx].engine;

   // --- ENGINE 1: FX H1 Trend Crossover & Pullback Continuation ---
   if(eng == AP_FX_TREND_PB)
   {
      if(InpFXTrendUseSession && !InHourWindow(dt.hour, InpFXTrendStartHour, InpFXTrendEndHour))
         return(0);

      if(g_slots[idx].lastEntryBarTime > 0 && InpFXTrendCooldownBars > 0)
      {
         int barsSince = iBarShift(sym, PERIOD_H1, g_slots[idx].lastEntryBarTime);
         if(barsSince >= 0 && barsSince < InpFXTrendCooldownBars)
            return(0);
      }

      double atr[], e20[], e50[], e200[], adx[], pdi[], mdi[], wpr[], d1e50[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(e20, true); ArraySetAsSeries(e50, true);
      ArraySetAsSeries(e200, true); ArraySetAsSeries(adx, true); ArraySetAsSeries(pdi, true);
      ArraySetAsSeries(mdi, true); ArraySetAsSeries(wpr, true); ArraySetAsSeries(d1e50, true);
      if(CopyBuffer(g_slots[idx].hH1ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH1EMA20, 0, 0, 4, e20) < 3 ||
         CopyBuffer(g_slots[idx].hH1EMA50, 0, 0, 4, e50) < 3 ||
         CopyBuffer(g_slots[idx].hH1EMA200, 0, 0, 3, e200) < 2 ||
         CopyBuffer(g_slots[idx].hH1ADX, 0, 0, 3, adx) < 2 ||
         CopyBuffer(g_slots[idx].hH1ADX, 1, 0, 3, pdi) < 2 ||
         CopyBuffer(g_slots[idx].hH1ADX, 2, 0, 3, mdi) < 2 ||
         CopyBuffer(g_slots[idx].hH1WPR10, 0, 0, 4, wpr) < 3 ||
         CopyBuffer(g_slots[idx].hD1EMA50, 0, 0, 3, d1e50) < 2)
         return(0);

      double a1 = atr[1];
      if(a1 <= 0.0 || adx[1] < InpFXTrendMinADX) return(0);
      if(InpFXTrendRequireRisingADX && adx[1] <= adx[2]) return(0);
      g_slots[idx].lastATR = a1;

      double o1 = iOpen(sym, PERIOD_H1, 1);
      double c1 = iClose(sym, PERIOD_H1, 1);
      double l1 = iLow(sym, PERIOD_H1, 1), l2 = iLow(sym, PERIOD_H1, 2);
      double h1 = iHigh(sym, PERIOD_H1, 1), h2 = iHigh(sym, PERIOD_H1, 2);
      double d1c1 = iClose(sym, PERIOD_D1, 1);

      bool d1Bull = !InpFXTrendRequireD1EMA || (d1c1 > d1e50[1]);
      bool d1Bear = !InpFXTrendRequireD1EMA || (d1c1 < d1e50[1]);
      bool diBull = !InpFXTrendRequireDI || (pdi[1] > mdi[1]);
      bool diBear = !InpFXTrendRequireDI || (mdi[1] > pdi[1]);
      bool slopeBull = !InpFXTrendRequireFastSlope || (e20[1] > e20[2]);
      bool slopeBear = !InpFXTrendRequireFastSlope || (e20[1] < e20[2]);

      bool h4Bull = true, h4Bear = true;
      if(InpFXTrendRequireH4Align)
      {
         double h4e20[], h4e50[];
         ArraySetAsSeries(h4e20, true); ArraySetAsSeries(h4e50, true);
         double h4c1 = iClose(sym, PERIOD_H4, 1);
         if(CopyBuffer(g_slots[idx].hH4EMA20, 0, 0, 3, h4e20) < 2 ||
            CopyBuffer(g_slots[idx].hH4EMA50, 0, 0, 3, h4e50) < 2 || h4c1 <= 0.0)
            return(0);
         h4Bull = (h4c1 > h4e50[1] && h4e20[1] > h4e50[1]);
         h4Bear = (h4c1 < h4e50[1] && h4e20[1] < h4e50[1]);
      }

      if(e20[1] > e50[1] && e50[1] > e200[1] && c1 > e200[1] && d1Bull && diBull && slopeBull && h4Bull)
      {
         bool crossUp = (e20[2] <= e50[2]);
         bool pbUp    = (e20[2] > e50[2]) && c1 > e20[1] && c1 > o1 &&
                        (l1 <= e20[1] || l2 <= e20[2] || wpr[2] < InpFXTrendWPRPullback);
         bool trig = (InpFXTrendMode == AP_TREND_CROSS_ONLY && crossUp) ||
                     (InpFXTrendMode == AP_TREND_PB_ONLY && pbUp) ||
                     (InpFXTrendMode == AP_TREND_BOTH && (crossUp || pbUp));
         if(trig)
         {
            outSL = InpFXTrendSLATR * a1;
            outTP = InpFXTrendTPATR * a1;
            return(1);
         }
      }

      if(e20[1] < e50[1] && e50[1] < e200[1] && c1 < e200[1] && d1Bear && diBear && slopeBear && h4Bear)
      {
         bool crossDn = (e20[2] >= e50[2]);
         bool pbDn    = (e20[2] < e50[2]) && c1 < e20[1] && c1 < o1 &&
                        (h1 >= e20[1] || h2 >= e20[2] || wpr[2] > (-100.0 - InpFXTrendWPRPullback));
         bool trig = (InpFXTrendMode == AP_TREND_CROSS_ONLY && crossDn) ||
                     (InpFXTrendMode == AP_TREND_PB_ONLY && pbDn) ||
                     (InpFXTrendMode == AP_TREND_BOTH && (crossDn || pbDn));
         if(trig)
         {
            outSL = InpFXTrendSLATR * a1;
            outTP = InpFXTrendTPATR * a1;
            return(-1);
         }
      }
      return(0);
   }

   // --- ENGINE 2: FX D1 Currency Strength + H1 Pullback Confirm ---
   if(eng == AP_FX_CS_PB)
   {
      if(!InHourWindow(dt.hour, InpCSPBStartHour, InpCSPBEndHour))
         return(0);

      datetime h1Now = iTime(sym, PERIOD_H1, 0);
      if(h1Now == 0 || !RefreshD1CurrencyStrength(h1Now))
         return(0);

      int bIdx = FindCcyIdx(StringSubstr(sym, 0, 3));
      int qIdx = FindCcyIdx(StringSubstr(sym, 3, 3));
      if(bIdx < 0 || qIdx < 0) return(0);

      double diff = g_ccyD1Z[bIdx] - g_ccyD1Z[qIdx];
      int side = 0;
      if(diff >= InpCSPBMinDiff) side = 1;
      else if(diff <= -InpCSPBMinDiff) side = -1;
      if(side == 0) return(0);

      double rsi14[], atr[], adx[];
      ArraySetAsSeries(rsi14, true); ArraySetAsSeries(atr, true); ArraySetAsSeries(adx, true);
      if(CopyBuffer(g_slots[idx].hH1RSI14, 0, 0, 4, rsi14) < 3 ||
         CopyBuffer(g_slots[idx].hH1ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH1ADX, 0, 0, 3, adx) < 2)
         return(0);

      double a1 = atr[1];
      if(a1 <= 0.0) return(0);
      if(InpCSPBMinADX > 0.0 && adx[1] < InpCSPBMinADX) return(0);

      double o1 = iOpen(sym, PERIOD_H1, 1);
      double c1 = iClose(sym, PERIOD_H1, 1);
      if(side > 0 && !(c1 > o1 && (rsi14[1] <= InpCSPBRSI14Low || rsi14[2] <= InpCSPBRSI14Low)))
         return(0);
      if(side < 0 && !(c1 < o1 && (rsi14[1] >= InpCSPBRSI14High || rsi14[2] >= InpCSPBRSI14High)))
         return(0);

      double swapPts = (side > 0) ? SymbolInfoDouble(sym, SYMBOL_SWAP_LONG)
                                  : SymbolInfoDouble(sym, SYMBOL_SWAP_SHORT);
      if(swapPts < InpCSPBMinSwapPts) return(0);

      g_slots[idx].lastATR = a1;
      outPriority = MathAbs(diff);
      outSL = InpCSPBSLH1ATR * a1;
      outTP = InpCSPBTPH1ATR * a1;
      return(side);
   }

   // --- ENGINE 3: Gold H1 Trend Pullback + NY-Close Rebound ---
   if(eng == AP_GOLD_TREND)
   {
      if(dt.hour >= 22) return(0);
      int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;

      double atr[], wpr[], h1e200[], adx[], d1e20[], d1e50[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(wpr, true);
      ArraySetAsSeries(h1e200, true); ArraySetAsSeries(adx, true);
      ArraySetAsSeries(d1e20, true); ArraySetAsSeries(d1e50, true);
      if(CopyBuffer(g_slots[idx].hH1ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH1WPR10, 0, 0, 4, wpr) < 3 ||
         CopyBuffer(g_slots[idx].hH1EMA200, 0, 0, 3, h1e200) < 2 ||
         CopyBuffer(g_slots[idx].hH1ADX, 0, 0, 3, adx) < 2 ||
         CopyBuffer(g_slots[idx].hD1EMA20, 0, 0, 3, d1e20) < 2 ||
         CopyBuffer(g_slots[idx].hD1EMA50, 0, 0, 8, d1e50) < 7)
         return(0);

      double a1 = atr[1];
      double d1c = iClose(sym, PERIOD_D1, 1);
      double h1o1 = iOpen(sym, PERIOD_H1, 1);
      double h1c1 = iClose(sym, PERIOD_H1, 1);
      if(a1 <= 0.0 || d1c <= 0.0 || h1c1 <= 0.0) return(0);
      if(InpGoldMaxH1ADX > 0.0 && adx[1] > InpGoldMaxH1ADX) return(0);
      g_slots[idx].lastATR = a1;

      bool nyWin  = InpGoldUseNYCloseWindow && InHourWindow(dt.hour, InpGoldNYStartHour, InpGoldNYEndHour) && (g_slots[idx].lastTradeDayKey != dayKey);
      bool dayWin = InpGoldUseDayPullback   && (dt.hour >= 7 && dt.hour <= 18)  && (adx[1] >= InpGoldDayMinADX);
      bool d1Ema20Bull = !InpGoldRequireD1EMA20Gt50 || (d1e20[1] > d1e50[1]);
      bool d1Ema20Bear = !InpGoldRequireD1EMA20Gt50 || (d1e20[1] < d1e50[1]);

      if(d1c > d1e50[1] && d1Ema20Bull && d1e50[1] > d1e50[6])
      {
         bool trigNY  = nyWin && (wpr[1] < InpGoldWPRThresh);
         bool trigDay = dayWin && h1c1 > h1e200[1] && h1c1 > h1o1 &&
                        (wpr[1] < InpGoldWPRThresh || wpr[2] < InpGoldWPRThresh);
         if(trigNY || trigDay)
         {
            outSL = InpGoldSLH1ATR * a1;
            outTP = InpGoldTPH1ATR * a1;
            return(1);
         }
      }
      if(InpGoldAllowShort && d1c < d1e50[1] && d1Ema20Bear && d1e50[1] < d1e50[6])
      {
         double obWPR = -100.0 - InpGoldWPRThresh;
         bool trigNY  = nyWin && (wpr[1] > obWPR);
         bool trigDay = dayWin && h1c1 < h1e200[1] && h1c1 < h1o1 &&
                        (wpr[1] > obWPR || wpr[2] > obWPR);
         if(trigNY || trigDay)
         {
            outSL = InpGoldSLH1ATR * a1;
            outTP = InpGoldTPH1ATR * a1;
            return(-1);
         }
      }
      return(0);
   }

   // --- ENGINE 4: Global Indices H4 RSI(2)/WPR Pullback ---
   if(eng == AP_IDX_H4_PB)
   {
      if(dt.hour >= 22) return(0);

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

      double a1 = atr[1];
      double o1 = iOpen(sym, PERIOD_H4, 1);
      double c1 = iClose(sym, PERIOD_H4, 1);
      if(a1 <= 0.0 || c1 <= 0.0) return(0);
      if(InpIdxH4MinADX > 0.0 && adx[1] < InpIdxH4MinADX) return(0);
      g_slots[idx].lastATR = a1;

      bool os1 = (InpIdxH4RSI2Max > 0.0 && r2[1] < InpIdxH4RSI2Max) ||
                 (InpIdxH4WPRLevel < 0.0 && wpr[1] < InpIdxH4WPRLevel);
      bool os2 = (InpIdxH4RSI2Max > 0.0 && r2[2] < InpIdxH4RSI2Max) ||
                 (InpIdxH4WPRLevel < 0.0 && wpr[2] < InpIdxH4WPRLevel);
      bool longTrig = InpIdxH4RequireConfirm ? ((os1 || os2) && c1 > o1) : os1;

      if(c1 > e50[1] && e50[1] > e200[1] && e50[1] > e50[6] && longTrig)
      {
         outSL = InpIdxH4SLATR * a1;
         outTP = InpIdxH4TPATR * a1;
         return(1);
      }

      if(InpIdxH4AllowShorts)
      {
         bool ob1 = (InpIdxH4RSI2Max > 0.0 && r2[1] > (100.0 - InpIdxH4RSI2Max)) ||
                    (InpIdxH4WPRLevel < 0.0 && wpr[1] > (-100.0 - InpIdxH4WPRLevel));
         bool ob2 = (InpIdxH4RSI2Max > 0.0 && r2[2] > (100.0 - InpIdxH4RSI2Max)) ||
                    (InpIdxH4WPRLevel < 0.0 && wpr[2] > (-100.0 - InpIdxH4WPRLevel));
         bool shortTrig = InpIdxH4RequireConfirm ? ((ob1 || ob2) && c1 < o1) : ob1;

         if(c1 < e50[1] && e50[1] < e200[1] && e50[1] < e50[6] && shortTrig)
         {
            outSL = InpIdxH4SLATR * a1;
            outTP = InpIdxH4TPATR * a1;
            return(-1);
         }
      }
      return(0);
   }

   // --- ENGINE 5: Pre-NY M15 Box -> NY Breakout ---
   if(eng == AP_NY_BREAKOUT)
   {
      if(dt.hour < InpBrkBoxEndHour || dt.hour >= InpBrkCutoffHour)
         return(0);
      int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;
      if(g_slots[idx].lastTradeDayKey == dayKey)
         return(0);

      MqlDateTime bStartDt = dt, bEndDt = dt;
      bStartDt.hour = InpBrkBoxStartHour; bStartDt.min = 0; bStartDt.sec = 0;
      bEndDt.hour   = InpBrkBoxEndHour;   bEndDt.min   = 0; bEndDt.sec   = 0;
      datetime boxStart = StructToTime(bStartDt);
      datetime boxEnd   = StructToTime(bEndDt);

      MqlRates m15[];
      ArraySetAsSeries(m15, true);
      int copied = CopyRates(sym, PERIOD_M15, 1, 96, m15);
      if(copied < 10) return(0);

      double boxHigh = -1.0, boxLow = 1e18;
      int boxBars = 0;
      for(int k = 0; k < copied; k++)
      {
         if(m15[k].time >= boxStart && m15[k].time < boxEnd)
         {
            if(m15[k].high > boxHigh) boxHigh = m15[k].high;
            if(m15[k].low  < boxLow)  boxLow  = m15[k].low;
            boxBars++;
         }
      }
      if(boxBars < 8 || boxHigh <= boxLow) return(0);
      double boxRange = boxHigh - boxLow;

      double m15atr[], h1atr[], h1e200[], h1adx[];
      ArraySetAsSeries(m15atr, true); ArraySetAsSeries(h1atr, true);
      ArraySetAsSeries(h1e200, true); ArraySetAsSeries(h1adx, true);
      if(CopyBuffer(g_slots[idx].hM15ATR, 0, 0, 3, m15atr) < 2 ||
         CopyBuffer(g_slots[idx].hH1ATR, 0, 0, 3, h1atr) < 2 ||
         CopyBuffer(g_slots[idx].hH1EMA200, 0, 0, 3, h1e200) < 2 ||
         CopyBuffer(g_slots[idx].hH1ADX, 0, 0, 3, h1adx) < 2)
         return(0);

      double ma1 = m15atr[1], ha1 = h1atr[1];
      if(ma1 <= 0.0 || ha1 <= 0.0) return(0);
      if(boxRange < InpBrkMinRangeH1ATR * ha1 || boxRange > InpBrkMaxRangeH1ATR * ha1)
         return(0);
      if(InpBrkMinH1ADX > 0.0 && h1adx[1] < InpBrkMinH1ADX)
         return(0);

      g_slots[idx].lastATR = ma1;
      double c1 = m15[0].close, o1 = m15[0].open, c2 = m15[1].close;
      if(MathAbs(c1 - o1) < InpBrkMinBodyM15ATR * ma1) return(0);

      if(c1 > boxHigh && c2 <= boxHigh && c1 > h1e200[1] && (c1 - boxHigh) <= InpBrkMaxOvershootBox * boxRange)
      {
         outSL = InpBrkSLM15ATR * ma1;
         outTP = outSL * InpBrkTPRatio;
         return(1);
      }
      if(c1 < boxLow && c2 >= boxLow && c1 < h1e200[1] && (boxLow - c1) <= InpBrkMaxOvershootBox * boxRange)
      {
         outSL = InpBrkSLM15ATR * ma1;
         outTP = outSL * InpBrkTPRatio;
         return(-1);
      }
      return(0);
   }

   return(0);
}

//+------------------------------------------------------------------+
//| Position Lookup, Sizing & Accounting Helpers                     |
//+------------------------------------------------------------------+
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
      "=== ApexPortfolio_EA v1.10 (Strict TP > SL) ===\nMagic: %I64u | Slots: %d | Open: %d/%d\nBalance: $%.2f | Equity: $%.2f\nState: %s",
      InpMagicNumber, g_slotCount, openCnt, InpMaxGlobalPositions, bal, eq,
      (g_dailyHalted ? "DAILY HALTED" : "ACTIVE")
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
