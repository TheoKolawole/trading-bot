//+------------------------------------------------------------------+
//|                                            ApexMultiAsset_EA.mq5 |
//|     4-Sleeve Multi-Asset High-Winrate Portfolio Expert Advisor   |
//|   - Sleeve 1: Gold H1 WPR(10) Trend Pullback                     |
//|   - Sleeve 2: Global Indices H4 RSI(2) & WPR(10) Pullbacks       |
//|   - Sleeve 3: FX NY-Open (13-14 GMT) H4+D1 Flush Reversal        |
//|   - Sleeve 4: FX Asian/London H1 Overshoot & H4 Swing Exhaustion |
//|   - Strictly closed-bar signals, zero partial closes, shared DD  |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.10"
#property description "4-Sleeve Multi-Asset High-Winrate Portfolio EA."
#property description "Combines Metals, Global Equity Indices, and 3 uncorrelated FX sleeves"
#property description "with position-level exits, closed-bar logic, and live-trading safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_AX_SLEEVE
{
   AX_GOLD_H1    = 0, // Gold H1 WPR(10) Pullback
   AX_IDX_H4_RSI = 1, // Index H4 RSI(2) Pullback (Profit-Only RSI Exit)
   AX_IDX_H4_WPR = 2, // Index H4 WPR(10) Pullback (Profit-Only HI1/SMA5 Exit)
   AX_FX_NYFLUSH = 3, // FX NY-Open (13-14 GMT) H4+D1 Flush Reversal
   AX_FX_ASIAN   = 4, // FX Asian/London (02-11 GMT) H1 Z+RSI Overshoot
   AX_FX_H4SWING = 5  // FX H4 Exhaustion + H1 EMA13 Confirmation
};

enum ENUM_AX_PROF_EXIT
{
   AX_EXIT_FIXED_TP = 0, // Fixed TP Only
   AX_EXIT_RSI2     = 1, // Profit-Only Exit on RSI(2) > 65 / < 35
   AX_EXIT_HI1      = 2, // Profit-Only Exit on Close > High[1] / < Low[1]
   AX_EXIT_SMA5     = 3  // Profit-Only Exit on Close > SMA(5) / < SMA(5)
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
input int      InpFridayCutoffHour     = 20;     // Friday Cutoff Hour (GMT+0 Server)

input group "=== 2. Sleeve 1: Gold H1 WPR(10) Trend Pullback ==="
input bool     InpEnableGoldH1         = true;   // Enable Gold H1 WPR(10) Sleeve
input string   InpGoldSymbol           = "XAUUSDm"; // Gold Symbol
input double   InpGoldRiskPct          = 0.50;   // Gold Risk Per Trade (% Equity)
input int      InpGoldWPRPeriod        = 10;     // Gold WPR Period
input double   InpGoldWPRLevel         = -90.0;  // Gold WPR Oversold Threshold (<)
input int      InpGoldEMAPeriod        = 200;    // Gold H1 Trend EMA Period
input int      InpGoldEMASlopeShift    = 5;      // Gold EMA Rising Slope Lookback (H1 Bars)
input double   InpGoldSLATRMult        = 3.50;   // Gold SL Multiplier (x H1 ATR)
input double   InpGoldTPtoSLRatio      = 0.45;   // Gold TP : SL Ratio
input int      InpGoldMaxHoldBars      = 24;     // Gold Max Hold (H1 Bars)
input int      InpGoldExclHour1        = 5;      // Gold Excluded Hour #1 (-1=None)
input int      InpGoldExclHour2        = 14;     // Gold Excluded Hour #2 (-1=None)
input bool     InpGoldSkipWedLate      = true;   // Skip Gold New Entries Late Wednesday (3x Swap Guard)
input int      InpGoldWedSkipHour      = 19;     // Wednesday Skip Start Hour (GMT+0 Server)
input bool     InpGoldCloseWedRollover = true;   // Close Open Gold Before Wed 3x Swap Rollover
input int      InpGoldWedCloseHour     = 20;     // Wednesday Rollover Close Hour (GMT+0 Server)

input group "=== 3. Sleeve 2: Global Indices H4 Pullbacks ==="
input bool     InpEnableUS500H4        = true;   // Enable US500m H4 RSI(2) Sleeve
input string   InpUS500Symbol          = "US500m"; // US500 Symbol
input bool     InpEnableUSTECWPR       = true;   // Enable USTECm H4 WPR(10) Bidirectional Sleeve
input bool     InpEnableUSTECRSI       = true;   // Enable USTECm H4 RSI(2) Long Sleeve
input string   InpUSTECSymbol          = "USTECm"; // USTEC Symbol
input bool     InpEnableAUS200H4       = true;   // Enable AUS200m H4 WPR(10) Long Sleeve
input string   InpAUS200Symbol         = "AUS200m"; // AUS200 Symbol
input bool     InpEnableUK100H4        = true;   // Enable UK100m H4 WPR(10) Long Sleeve
input string   InpUK100Symbol          = "UK100m"; // UK100 Symbol
input bool     InpUK100UseFixedTP      = true;   // UK100m: Use Fixed TP Instead of HI1 Profit Exit
input double   InpUK100FixedTPRatio    = 0.45;   // UK100m: Fixed TP : SL Ratio
input double   InpUK100WPRLevel        = -85.0;  // UK100m: WPR(10) Oversold Threshold (<)
input bool     InpEnableJP225H4        = true;   // Enable JP225m H4 WPR(10) Bidirectional Sleeve
input string   InpJP225Symbol          = "JP225m"; // JP225 Symbol
input double   InpIdxRiskPct           = 0.45;   // Indices Risk Per Trade (% Equity)
input double   InpIdxES_SLATRMult      = 3.00;   // US500m SL Multiplier (x H4 ATR)
input double   InpIdxOther_SLATRMult   = 2.50;   // USTEC/AUS200/UK100/JP225 SL Multiplier (x H4 ATR)
input double   InpIdxSafetyTPRatio     = 1.50;   // Indices Safety TP Cap (x SL)
input int      InpIdxMaxHoldBars       = 24;     // Indices Max Hold (H4 Bars)
input double   InpIdxRSI2Oversold      = 10.0;   // Indices RSI(2) Buy Threshold (<)
input double   InpIdxRSI2Exit          = 65.0;   // Indices RSI(2) Profit-Exit Threshold (>)
input double   InpIdxWPRLevel          = -90.0;  // Indices WPR(10) Threshold (<-90 / >-10)
input double   InpIdxMaxSpreadToSLPct  = 20.0;   // Indices Max Spread (% of SL)
input bool     InpIdxUseFixedTPOnly    = false;  // Indices: Strict TP > SL Fixed TP Only (No Sub-1R Early Exit)
input double   InpIdxFixedTPRatio      = 1.80;   // Indices: Fixed TP : SL Ratio (When UseFixedTPOnly=true)
input int      InpIdxMaxPositions      = 0;      // Indices: Max Concurrent Index Positions (0=Off)

input group "=== 4. Sleeve 3: FX NY-Open (13-14 GMT) Flush Reversal ==="
input bool     InpEnableFXNYFlush      = true;   // Enable FX NY-Open Flush Reversal
input string   InpFXNYFlushSymbols     = "AUDCADm,AUDCHFm,AUDJPYm,AUDNZDm,AUDUSDm,CADCHFm,CADJPYm,CHFJPYm,EURAUDm,EURCADm,EURCHFm,EURGBPm,EURJPYm,EURUSDm,GBPAUDm,GBPCADm,GBPCHFm,GBPJPYm,GBPUSDm,NZDCADm,NZDCHFm,NZDJPYm,NZDUSDm,USDCADm,USDCHFm,USDJPYm"; // FX NY-Flush Symbols CSV
input double   InpFXNYRiskPct          = 0.25;   // FX NY-Flush Risk Per Trade (% Equity)
input int      InpFXNYStartHour        = 13;     // NY-Flush Start Hour (GMT+0)
input int      InpFXNYEndHour          = 14;     // NY-Flush End Hour (GMT+0, Inclusive)
input double   InpFXNYMinDATR          = 0.75;   // Min Intraday Flush From DayOpen (x D1 ATR)
input double   InpFXNYMaxDATR          = 2.40;   // Max Intraday Flush From DayOpen (x D1 ATR)
input double   InpFXNYMinBodyATR       = 0.15;   // Min H1 Reversal Body (x H1 ATR)
input double   InpFXNYSLDATR           = 1.00;   // SL Distance (x D1 ATR)
input double   InpFXNYTPtoSL           = 0.55;   // TP : SL Ratio

input group "=== 5. Sleeve 4A: FX Asian/London (02-11 GMT) H1 Overshoot ==="
input bool     InpEnableFXAsian        = true;   // Enable FX Asian/London H1 Overshoot
input string   InpFXAsianSymbols       = "EURUSDm,GBPUSDm,USDCHFm,AUDUSDm,USDCADm,NZDUSDm,USDJPYm,EURJPYm,CHFJPYm,CADJPYm,EURCADm,EURAUDm"; // FX Asian-H1 Symbols CSV
input double   InpFXAsianRiskPct       = 0.25;   // FX Asian-H1 Risk Per Trade (% Equity)
input int      InpFXAsianStartHour     = 2;      // Asian-H1 Start Hour (GMT+0)
input int      InpFXAsianEndHour       = 11;     // Asian-H1 End Hour (GMT+0, Inclusive)
input double   InpFXAsianMaxH4ADX      = 25.0;   // Max H4 ADX(14) Allowed (<)
input double   InpFXAsianMinZ          = 2.00;   // Min |H1 Z-Score(20)| (>=)
input double   InpFXAsianRSILow        = 21.0;   // H1 RSI(14) Oversold (<=)
input double   InpFXAsianRSIHigh       = 79.0;   // H1 RSI(14) Overbought (>=)
input double   InpFXAsianSLDATR        = 2.00;   // SL Distance (x D1 ATR)
input double   InpFXAsianTPtoSL        = 0.50;   // TP : SL Ratio
input double   InpFXAsianMaxSpreadSL   = 5.0;    // Max Entry Spread (% of SL)

input group "=== 6. Sleeve 4B: FX H4 Swing Exhaustion + H1 EMA13 ==="
input bool     InpEnableFXH4Swing      = true;   // Enable FX H4 Swing Exhaustion
input string   InpFXH4SwingSymbols     = "EURUSDm,GBPUSDm,USDCHFm,AUDUSDm,USDCADm,NZDUSDm,USDJPYm"; // FX H4-Swing Symbols CSV
input double   InpFXSwingRiskPct       = 0.25;   // FX H4-Swing Risk Per Trade (% Equity)
input int      InpFXSwingStartHour     = 1;      // H4-Swing Start Hour (GMT+0)
input int      InpFXSwingEndHour       = 21;     // H4-Swing End Hour (GMT+0, Inclusive)
input double   InpFXSwingMinZ          = 2.30;   // Min |H4 Z-Score(20)| (>=)
input double   InpFXSwingRSILow        = 26.0;   // H4 RSI(14) Oversold (<=)
input double   InpFXSwingRSIHigh       = 74.0;   // H4 RSI(14) Overbought (>=)
input int      InpFXSwingH1EMAPeriod   = 13;     // H1 Confirmation EMA Period
input double   InpFXSwingSLDATR        = 1.50;   // SL Distance (x D1 ATR)
input double   InpFXSwingTPtoSL        = 0.50;   // TP : SL Ratio
input double   InpFXSwingMaxSpreadSL   = 5.0;    // Max Entry Spread (% of SL)

input group "=== 7. Safety Lock, Identification & Display ==="
input bool     InpAllowLiveTrading     = false;  // SAFETY LOCK: Must be true on Real Accounts
input ulong    InpMagicNumber          = 750500; // Unique Magic Number
input string   InpTradeComment         = "Apex4S"; // Comment Prefix (Max 16 chars)
input bool     InpShowChartHUD         = true;   // Show On-Chart Portfolio HUD
input string   InpTesterEquityFile     = "apex_equity.csv"; // Strategy Tester Equity CSV Output

//+------------------------------------------------------------------+
//| Slot Data Structure                                              |
//+------------------------------------------------------------------+
struct SAxSlot
{
   ENUM_AX_SLEEVE    sleeve;
   ENUM_AX_PROF_EXIT profExit;
   ENUM_TIMEFRAMES   evalTF;
   string            symbol;
   string            tag;
   string            commentTag;
   bool              allowLong;
   bool              allowShort;
   double            riskPct;
   double            slMult;
   double            tpRatio;
   double            wprLevel;
   double            maxSpreadSLPct;
   int               maxHoldBars;
   double            pipSize;
   int               digits;
   double            point;

   // Indicator handles (INVALID_HANDLE if unused by this sleeve)
   int               hSignalATR;
   int               hWPR;
   int               hEMA200;
   int               hH4EMA50;
   int               hH4EMA200;
   int               hH4RSI2;
   int               hH4WPR10;
   int               hH4SMA5;
   int               hH4ATR;
   int               hH4Bands;
   int               hH4RSI14;
   int               hH4ADX;
   int               hH1Bands;
   int               hH1RSI14;
   int               hH1EMA13;
   int               hD1ATR;
   int               hD1EMA20;

   datetime          lastEvalBarTime;
   datetime          lastExitBarTime;
   int               lastTradeDayKey;
   double            lastATR;
};

CTrade  g_trade;
SAxSlot g_slots[];
int     g_slotCount     = 0;
bool    g_dailyHalted   = false;
datetime g_lastHudTime  = 0;
int      g_eqCsvHandle  = INVALID_HANDLE;
datetime g_lastEqBarTime = 0;

//+------------------------------------------------------------------+
//| Helper: Release Slot Handles                                     |
//+------------------------------------------------------------------+
void ReleaseHandleSafe(int &h)
{
   if(h != INVALID_HANDLE)
   {
      IndicatorRelease(h);
      h = INVALID_HANDLE;
   }
}

void ReleaseAllSlots()
{
   for(int i = 0; i < g_slotCount; i++)
   {
      ReleaseHandleSafe(g_slots[i].hSignalATR);
      ReleaseHandleSafe(g_slots[i].hWPR);
      ReleaseHandleSafe(g_slots[i].hEMA200);
      ReleaseHandleSafe(g_slots[i].hH4EMA50);
      ReleaseHandleSafe(g_slots[i].hH4EMA200);
      ReleaseHandleSafe(g_slots[i].hH4RSI2);
      ReleaseHandleSafe(g_slots[i].hH4WPR10);
      ReleaseHandleSafe(g_slots[i].hH4SMA5);
      ReleaseHandleSafe(g_slots[i].hH4ATR);
      ReleaseHandleSafe(g_slots[i].hH4Bands);
      ReleaseHandleSafe(g_slots[i].hH4RSI14);
      ReleaseHandleSafe(g_slots[i].hH4ADX);
      ReleaseHandleSafe(g_slots[i].hH1Bands);
      ReleaseHandleSafe(g_slots[i].hH1RSI14);
      ReleaseHandleSafe(g_slots[i].hH1EMA13);
      ReleaseHandleSafe(g_slots[i].hD1ATR);
      ReleaseHandleSafe(g_slots[i].hD1EMA20);
   }
   ArrayResize(g_slots, 0);
   g_slotCount = 0;
}

//+------------------------------------------------------------------+
//| Helper: Add & Initialize One Sleeve Slot                         |
//+------------------------------------------------------------------+
bool AddSleeveSlot(const ENUM_AX_SLEEVE sleeve, const ENUM_AX_PROF_EXIT profExit,
                   const ENUM_TIMEFRAMES evalTF, const string rawSym, const string tag,
                   const bool allowLong, const bool allowShort, const double riskPct,
                   const double slMult, const double tpRatio, const double maxSpreadSLPct,
                   const int maxHoldBars, const double wprLevel = -90.0)
{
   string sym = rawSym;
   StringTrimLeft(sym);
   StringTrimRight(sym);
   if(StringLen(sym) == 0) return(false);

   if(!SymbolSelect(sym, true))
   {
      PrintFormat("[INIT WARN] Slot %s/%s: SymbolSelect failed — skipping.", tag, sym);
      return(false);
   }
   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_DISABLED)
   {
      PrintFormat("[INIT WARN] Slot %s/%s: Trade disabled — skipping.", tag, sym);
      return(false);
   }

   SAxSlot s;
   s.sleeve          = sleeve;
   s.profExit        = profExit;
   s.evalTF          = evalTF;
   s.symbol          = sym;
   s.tag             = tag;
   s.commentTag      = StringSubstr(InpTradeComment + ":" + tag, 0, 30);
   s.allowLong       = allowLong;
   s.allowShort      = allowShort;
   s.riskPct         = riskPct;
   s.slMult          = slMult;
   s.tpRatio         = tpRatio;
   s.wprLevel        = wprLevel;
   s.maxSpreadSLPct  = maxSpreadSLPct;
   s.maxHoldBars     = maxHoldBars;
   s.pipSize         = BotBridge_PipSize(sym);
   s.digits          = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   s.point           = SymbolInfoDouble(sym, SYMBOL_POINT);
   s.hSignalATR      = INVALID_HANDLE;
   s.hWPR            = INVALID_HANDLE;
   s.hEMA200         = INVALID_HANDLE;
   s.hH4EMA50        = INVALID_HANDLE;
   s.hH4EMA200       = INVALID_HANDLE;
   s.hH4RSI2         = INVALID_HANDLE;
   s.hH4WPR10        = INVALID_HANDLE;
   s.hH4SMA5         = INVALID_HANDLE;
   s.hH4ATR          = INVALID_HANDLE;
   s.hH4Bands        = INVALID_HANDLE;
   s.hH4RSI14        = INVALID_HANDLE;
   s.hH4ADX          = INVALID_HANDLE;
   s.hH1Bands        = INVALID_HANDLE;
   s.hH1RSI14        = INVALID_HANDLE;
   s.hH1EMA13        = INVALID_HANDLE;
   s.hD1ATR          = INVALID_HANDLE;
   s.hD1EMA20        = INVALID_HANDLE;
   s.lastEvalBarTime = 0;
   s.lastExitBarTime = 0;
   s.lastTradeDayKey = 0;
   s.lastATR         = 0.0;

   bool ok = true;
   if(sleeve == AX_GOLD_H1)
   {
      s.hSignalATR = iATR(sym, PERIOD_H1, 14);
      s.hWPR       = iWPR(sym, PERIOD_H1, InpGoldWPRPeriod);
      s.hEMA200    = iMA(sym, PERIOD_H1, InpGoldEMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      ok = (s.hSignalATR != INVALID_HANDLE && s.hWPR != INVALID_HANDLE && s.hEMA200 != INVALID_HANDLE);
   }
   else if(sleeve == AX_IDX_H4_RSI)
   {
      s.hH4ATR    = iATR(sym, PERIOD_H4, 14);
      s.hH4EMA50  = iMA(sym, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4EMA200 = iMA(sym, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4RSI2   = iRSI(sym, PERIOD_H4, 2, PRICE_CLOSE);
      ok = (s.hH4ATR != INVALID_HANDLE && s.hH4EMA50 != INVALID_HANDLE &&
            s.hH4EMA200 != INVALID_HANDLE && s.hH4RSI2 != INVALID_HANDLE);
   }
   else if(sleeve == AX_IDX_H4_WPR)
   {
      s.hH4ATR    = iATR(sym, PERIOD_H4, 14);
      s.hH4EMA50  = iMA(sym, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4EMA200 = iMA(sym, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      s.hH4WPR10  = iWPR(sym, PERIOD_H4, 10);
      if(profExit == AX_EXIT_SMA5)
         s.hH4SMA5 = iMA(sym, PERIOD_H4, 5, 0, MODE_SMA, PRICE_CLOSE);
      ok = (s.hH4ATR != INVALID_HANDLE && s.hH4EMA50 != INVALID_HANDLE &&
            s.hH4EMA200 != INVALID_HANDLE && s.hH4WPR10 != INVALID_HANDLE &&
            (profExit != AX_EXIT_SMA5 || s.hH4SMA5 != INVALID_HANDLE));
   }
   else if(sleeve == AX_FX_NYFLUSH)
   {
      s.hSignalATR = iATR(sym, PERIOD_H1, 14);
      s.hH4EMA50   = iMA(sym, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1ATR     = iATR(sym, PERIOD_D1, 14);
      s.hD1EMA20   = iMA(sym, PERIOD_D1, 20, 0, MODE_EMA, PRICE_CLOSE);
      ok = (s.hSignalATR != INVALID_HANDLE && s.hH4EMA50 != INVALID_HANDLE &&
            s.hD1ATR != INVALID_HANDLE && s.hD1EMA20 != INVALID_HANDLE);
   }
   else if(sleeve == AX_FX_ASIAN)
   {
      s.hH1Bands = iBands(sym, PERIOD_H1, 20, 0, 1.0, PRICE_CLOSE);
      s.hH1RSI14 = iRSI(sym, PERIOD_H1, 14, PRICE_CLOSE);
      s.hH4ADX   = iADX(sym, PERIOD_H4, 14);
      s.hD1ATR   = iATR(sym, PERIOD_D1, 14);
      ok = (s.hH1Bands != INVALID_HANDLE && s.hH1RSI14 != INVALID_HANDLE &&
            s.hH4ADX != INVALID_HANDLE && s.hD1ATR != INVALID_HANDLE);
   }
   else if(sleeve == AX_FX_H4SWING)
   {
      s.hH4Bands = iBands(sym, PERIOD_H4, 20, 0, 1.0, PRICE_CLOSE);
      s.hH4RSI14 = iRSI(sym, PERIOD_H4, 14, PRICE_CLOSE);
      s.hH1EMA13 = iMA(sym, PERIOD_H1, InpFXSwingH1EMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
      s.hD1ATR   = iATR(sym, PERIOD_D1, 14);
      ok = (s.hH4Bands != INVALID_HANDLE && s.hH4RSI14 != INVALID_HANDLE &&
            s.hH1EMA13 != INVALID_HANDLE && s.hD1ATR != INVALID_HANDLE);
   }

   if(!ok)
   {
      ReleaseHandleSafe(s.hSignalATR); ReleaseHandleSafe(s.hWPR); ReleaseHandleSafe(s.hEMA200);
      ReleaseHandleSafe(s.hH4EMA50);   ReleaseHandleSafe(s.hH4EMA200); ReleaseHandleSafe(s.hH4RSI2);
      ReleaseHandleSafe(s.hH4WPR10);   ReleaseHandleSafe(s.hH4SMA5);   ReleaseHandleSafe(s.hH4ATR);
      ReleaseHandleSafe(s.hH4Bands);   ReleaseHandleSafe(s.hH4RSI14);  ReleaseHandleSafe(s.hH4ADX);
      ReleaseHandleSafe(s.hH1Bands);   ReleaseHandleSafe(s.hH1RSI14);  ReleaseHandleSafe(s.hH1EMA13);
      ReleaseHandleSafe(s.hD1ATR);     ReleaseHandleSafe(s.hD1EMA20);
      PrintFormat("[INIT WARN] Slot %s/%s: Indicator handle failed (err=%d) — skipping.", tag, sym, GetLastError());
      return(false);
   }

   int idx = g_slotCount;
   ArrayResize(g_slots, idx + 1);
   g_slots[idx] = s;
   g_slotCount++;
   return(true);
}

void AddCSVSlots(const ENUM_AX_SLEEVE sleeve, const string csv, const string tag,
                 const double riskPct, const double slMult, const double tpRatio,
                 const double maxSpreadSLPct)
{
   string parts[];
   int n = StringSplit(csv, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string sym = parts[i];
      StringTrimLeft(sym);
      StringTrimRight(sym);
      if(StringLen(sym) == 0) continue;

      bool dup = false;
      for(int j = 0; j < g_slotCount; j++)
      {
         if(g_slots[j].sleeve == sleeve && g_slots[j].symbol == sym)
         {
            dup = true;
            break;
         }
      }
      if(!dup)
         AddSleeveSlot(sleeve, AX_EXIT_FIXED_TP, PERIOD_H1, sym, tag, true, true,
                       riskPct, slMult, tpRatio, maxSpreadSLPct, 0);
   }
}

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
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

   // 1. Gold H1 WPR(10)
   if(InpEnableGoldH1)
      AddSleeveSlot(AX_GOLD_H1, AX_EXIT_FIXED_TP, PERIOD_H1, InpGoldSymbol, "AX_GOLD",
                    true, false, InpGoldRiskPct, InpGoldSLATRMult, InpGoldTPtoSLRatio, 20.0, InpGoldMaxHoldBars);

   // 2. Global Indices H4 Pullbacks
   ENUM_AX_PROF_EXIT idxRsiEx = InpIdxUseFixedTPOnly ? AX_EXIT_FIXED_TP : AX_EXIT_RSI2;
   ENUM_AX_PROF_EXIT idxHi1Ex = InpIdxUseFixedTPOnly ? AX_EXIT_FIXED_TP : AX_EXIT_HI1;
   ENUM_AX_PROF_EXIT idxSmaEx = InpIdxUseFixedTPOnly ? AX_EXIT_FIXED_TP : AX_EXIT_SMA5;
   ENUM_AX_PROF_EXIT idxUkEx  = InpIdxUseFixedTPOnly ? AX_EXIT_FIXED_TP : (InpUK100UseFixedTP ? AX_EXIT_FIXED_TP : AX_EXIT_HI1);
   double idxTpR   = InpIdxUseFixedTPOnly ? InpIdxFixedTPRatio : InpIdxSafetyTPRatio;
   double idxUkTpR = InpIdxUseFixedTPOnly ? InpIdxFixedTPRatio : (InpUK100UseFixedTP ? InpUK100FixedTPRatio : InpIdxSafetyTPRatio);

   if(InpEnableUS500H4)
      AddSleeveSlot(AX_IDX_H4_RSI, idxRsiEx, PERIOD_H4, InpUS500Symbol, "AX_ES",
                    true, false, InpIdxRiskPct, InpIdxES_SLATRMult, idxTpR, InpIdxMaxSpreadToSLPct, InpIdxMaxHoldBars);
   if(InpEnableUSTECWPR)
      AddSleeveSlot(AX_IDX_H4_WPR, idxHi1Ex, PERIOD_H4, InpUSTECSymbol, "AX_NQW",
                    true, true, InpIdxRiskPct, InpIdxOther_SLATRMult, idxTpR, InpIdxMaxSpreadToSLPct, InpIdxMaxHoldBars, InpIdxWPRLevel);
   if(InpEnableUSTECRSI)
      AddSleeveSlot(AX_IDX_H4_RSI, idxRsiEx, PERIOD_H4, InpUSTECSymbol, "AX_NQR",
                    true, false, InpIdxRiskPct, InpIdxOther_SLATRMult, idxTpR, InpIdxMaxSpreadToSLPct, InpIdxMaxHoldBars, InpIdxWPRLevel);
   if(InpEnableAUS200H4)
      AddSleeveSlot(AX_IDX_H4_WPR, idxSmaEx, PERIOD_H4, InpAUS200Symbol, "AX_AUS",
                    true, false, InpIdxRiskPct, InpIdxOther_SLATRMult, idxTpR, InpIdxMaxSpreadToSLPct, InpIdxMaxHoldBars, InpIdxWPRLevel);
   if(InpEnableUK100H4)
      AddSleeveSlot(AX_IDX_H4_WPR, idxUkEx, PERIOD_H4, InpUK100Symbol, "AX_UK",
                    true, false, InpIdxRiskPct, InpIdxOther_SLATRMult, idxUkTpR, InpIdxMaxSpreadToSLPct, InpIdxMaxHoldBars, InpUK100WPRLevel);
   if(InpEnableJP225H4)
      AddSleeveSlot(AX_IDX_H4_WPR, idxHi1Ex, PERIOD_H4, InpJP225Symbol, "AX_JP",
                    true, true, InpIdxRiskPct, InpIdxOther_SLATRMult, idxTpR, InpIdxMaxSpreadToSLPct, InpIdxMaxHoldBars, InpIdxWPRLevel);

   // 3. FX NY-Open Flush Reversal
   if(InpEnableFXNYFlush)
      AddCSVSlots(AX_FX_NYFLUSH, InpFXNYFlushSymbols, "AX_NYF",
                  InpFXNYRiskPct, InpFXNYSLDATR, InpFXNYTPtoSL, 20.0);

   // 4A. FX Asian/London H1 Overshoot
   if(InpEnableFXAsian)
      AddCSVSlots(AX_FX_ASIAN, InpFXAsianSymbols, "AX_ASN",
                  InpFXAsianRiskPct, InpFXAsianSLDATR, InpFXAsianTPtoSL, InpFXAsianMaxSpreadSL);

   // 4B. FX H4 Swing Exhaustion + H1 EMA13
   if(InpEnableFXH4Swing)
      AddCSVSlots(AX_FX_H4SWING, InpFXH4SwingSymbols, "AX_SWG",
                  InpFXSwingRiskPct, InpFXSwingSLDATR, InpFXSwingTPtoSL, InpFXSwingMaxSpreadSL);

   if(g_slotCount == 0)
   {
      Print("[INIT ERROR] Zero valid sleeve slots initialized.");
      ReleaseAllSlots();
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
         PrintFormat("[TESTER WARNING] Failed opening equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   EventSetTimer(60);

   PrintFormat("[INIT OK] ApexMultiAsset_EA v1.10 | Slots=%d | MaxGlobal=%d | DailyLoss=%.2f%% | Magic=%I64u",
               g_slotCount, InpMaxGlobalPositions, InpMaxDailyLossPct, InpMagicNumber);

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "ApexMultiAsset_EA", _Symbol, PERIOD_CURRENT,
                       "ACTIVE", InpTradeComment, GetSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "ApexMultiAsset_EA", _Symbol, PERIOD_CURRENT,
                          StringFormat("%s | Slots=%d | MaxGlobal=%d", InpTradeComment, g_slotCount, InpMaxGlobalPositions),
                          StringFormat("{\"slots\":%d,\"max_global\":%d}", g_slotCount, InpMaxGlobalPositions));
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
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
   ReleaseAllSlots();
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      Comment("");

   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "ApexMultiAsset_EA", _Symbol, PERIOD_CURRENT,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
}

//+------------------------------------------------------------------+
//| Tick & Timer Processing                                          |
//+------------------------------------------------------------------+
void OnTick()
{
   ProcessAllSlots();
}

void OnTimer()
{
   ProcessAllSlots();
}

void RecordTesterEquityIfNewBar()
{
   if(g_eqCsvHandle == INVALID_HANDLE)
      return;

   datetime nowT = TimeCurrent();
   datetime bucket15m = (nowT / 900) * 900;
   if(bucket15m == 0 || bucket15m <= g_lastEqBarTime)
      return;

   g_lastEqBarTime = bucket15m;
   FileWrite(g_eqCsvHandle, TimeToString(bucket15m, TIME_DATE | TIME_MINUTES),
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
}

void ProcessAllSlots()
{
   RecordTesterEquityIfNewBar();

   for(int i = 0; i < g_slotCount; i++)
   {
      string sym = g_slots[i].symbol;
      ENUM_TIMEFRAMES tf = g_slots[i].evalTF;
      if(Bars(sym, tf) < 210 || Bars(sym, PERIOD_D1) < 30)
         continue;

      datetime barTime = iTime(sym, tf, 0);
      if(barTime == 0)
         continue;

      if(g_slots[i].lastEvalBarTime == 0)
      {
         g_slots[i].lastEvalBarTime = barTime;
         continue;
      }

      if(barTime != g_slots[i].lastEvalBarTime)
      {
         bool done = EvaluateAndTradeSlot(i, barTime);
         if(done || (TimeCurrent() - barTime) >= 1200)
            g_slots[i].lastEvalBarTime = barTime;
         g_lastHudTime = 0;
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
      BotBridge_Heartbeat(InpMagicNumber, "ApexMultiAsset_EA", _Symbol, PERIOD_CURRENT,
                          (g_dailyHalted ? "HALTED" : "ACTIVE"), InpTradeComment,
                          GetSpreadPips(_Symbol, BotBridge_PipSize(_Symbol)), atr0);
   }
}

//+------------------------------------------------------------------+
//| Slot Management & Entry Evaluation                               |
//+------------------------------------------------------------------+
bool EvaluateAndTradeSlot(const int idx, const datetime curBarTime)
{
   string sym        = g_slots[idx].symbol;
   string cTag       = g_slots[idx].commentTag;
   ENUM_TIMEFRAMES tf = g_slots[idx].evalTF;

   // 1. Manage existing position owned by this (sleeve, symbol) slot
   ulong openTk = FindSlotPositionTicket(sym, cTag);
   if(openTk > 0)
   {
      ManageOpenSlotPosition(idx, openTk, curBarTime);
      return(true);
   }

   // 2. Cooldown & Same-Symbol Exclusivity (prevents overlapping positions / FIFO partial closes)
   if(g_slots[idx].lastExitBarTime == curBarTime)
      return(true);
   if(HasAnySymbolPosition(sym))
      return(true);

   // 3. Portfolio & Calendar Gates
   if(BotBridge_IsPaused(InpMagicNumber))
      return(true);

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return(true);

   if(InpMaxGlobalPositions > 0 && CountGlobalPositions() >= InpMaxGlobalPositions)
      return(true);
   if((g_slots[idx].sleeve == AX_IDX_H4_RSI || g_slots[idx].sleeve == AX_IDX_H4_WPR) &&
      InpIdxMaxPositions > 0 && CountIndexSleevePositions() >= InpIdxMaxPositions)
      return(true);

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      return(true);
   }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return(true);

   // 4. Evaluate Signal (+1 Buy, -1 Sell, 0 None) & SL/TP Distances
   double slDist = 0.0, tpDist = 0.0;
   int signal = EvaluateSleeveSignal(idx, dt, slDist, tpDist);
   if(signal == 0 || slDist <= 0.0 || tpDist <= 0.0)
      return(true);

   // 5. Quote, Spread & Market-Open Guard (retry quietly if market temporarily closed at rollover)
   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   datetime lastQuoteTime = (datetime)SymbolInfoInteger(sym, SYMBOL_TIME);
   if(lastQuoteTime > 0 && (TimeCurrent() - lastQuoteTime) > 300)
      return(false);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return(false);

   double spreadPx = ask - bid;
   if(g_slots[idx].maxSpreadSLPct > 0.0 && ((spreadPx / slDist) * 100.0 > g_slots[idx].maxSpreadSLPct))
      return(true);

   double minStop = GetSymbolMinStopDist(sym);
   if(slDist < minStop || tpDist < minStop)
      return(true);

   double entryPrice = (signal > 0) ? ask : bid;
   double lots = CalculateSlotLotSize(sym, slDist, g_slots[idx].riskPct);
   if(lots <= 0.0)
      return(true);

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
      int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;
      g_slots[idx].lastTradeDayKey = dayKey;
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      string dirStr = (signal > 0) ? "BUY" : "SELL";
      double pipSz = g_slots[idx].pipSize;
      double spPips = (pipSz > 0.0) ? (spreadPx / pipSz) : 0.0;

      PrintFormat("[APEX OK] %s %s %.2f %s @ %.*f | SL=%.*f TP=%.*f (RR=%.2f)",
                  g_slots[idx].tag, dirStr, lots, sym, digits, fillP, digits, sl, digits, tp, tpDist / slDist);

      BotBridge_LogTradeOpen(InpMagicNumber, "ApexMultiAsset_EA", sym, tf, tk,
                             dirStr, lots, entryPrice, fillP, sl, tp,
                             spPips, g_slots[idx].lastATR, cTag,
                             StringFormat("{\"sleeve\":\"%s\",\"rr\":%.2f}", g_slots[idx].tag, tpDist / slDist), pipSz);
      return(true);
   }
   else
   {
      uint rc = g_trade.ResultRetcode();
      // Retry within first 20 min of bar if market temporarily closed/off-quotes
      if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
         return(false);

      PrintFormat("[APEX FAIL] %s %s %.2f %s | rc=%u (%s)",
                  g_slots[idx].tag, (signal > 0 ? "BUY" : "SELL"), lots, sym,
                  rc, g_trade.ResultRetcodeDescription());
      return(true);
   }
}

//+------------------------------------------------------------------+
//| Manage Open Position (Time-Stop & Causal Profit-Only Exits)      |
//+------------------------------------------------------------------+
void ManageOpenSlotPosition(const int idx, const ulong tk, const datetime curBarTime)
{
   if(!PositionSelectByTicket(tk))
      return;

   string sym = g_slots[idx].symbol;
   ENUM_TIMEFRAMES tf = g_slots[idx].evalTF;
   datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
   int barsHeld = iBarShift(sym, tf, openTime);
   if(barsHeld < 1)
      return;

   int dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   bool shouldClose = false;
   string reason = "";

   if(g_slots[idx].maxHoldBars > 0 && barsHeld >= g_slots[idx].maxHoldBars)
   {
      shouldClose = true;
      reason = StringFormat("MaxHold %d/%d", barsHeld, g_slots[idx].maxHoldBars);
   }
   else if(g_slots[idx].sleeve == AX_GOLD_H1 && InpGoldCloseWedRollover && dir > 0)
   {
      MqlDateTime nowDt;
      TimeToStruct(TimeCurrent(), nowDt);
      if(nowDt.day_of_week == 3 && nowDt.hour >= InpGoldWedCloseHour)
      {
         shouldClose = true;
         reason = "WedRolloverGuard";
      }
   }

   if(!shouldClose && g_slots[idx].profExit != AX_EXIT_FIXED_TP)
   {
      double c1 = iClose(sym, tf, 1);
      double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID);
      double spPx = (ask > 0.0 && bid > 0.0 && ask >= bid) ? (ask - bid) : 0.0;
      double netOpen = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      bool inProfit = (netOpen > 0.0) && ((dir > 0) ? (c1 > entry) : ((c1 + spPx) < entry));

      if(inProfit)
      {
         if(g_slots[idx].profExit == AX_EXIT_RSI2)
         {
            double rsi2[];
            ArraySetAsSeries(rsi2, true);
            if(CopyBuffer(g_slots[idx].hH4RSI2, 0, 0, 3, rsi2) >= 2)
            {
               if((dir > 0 && rsi2[1] > InpIdxRSI2Exit) || (dir < 0 && rsi2[1] < (100.0 - InpIdxRSI2Exit)))
               {
                  shouldClose = true;
                  reason = StringFormat("RSI2 Profit Exit %.1f", rsi2[1]);
               }
            }
         }
         else if(g_slots[idx].profExit == AX_EXIT_HI1)
         {
            double h2 = iHigh(sym, tf, 2);
            double l2 = iLow(sym, tf, 2);
            if((dir > 0 && c1 > h2) || (dir < 0 && c1 < l2))
            {
               shouldClose = true;
               reason = "HI1 Profit Exit";
            }
         }
         else if(g_slots[idx].profExit == AX_EXIT_SMA5)
         {
            double sma5[];
            ArraySetAsSeries(sma5, true);
            if(CopyBuffer(g_slots[idx].hH4SMA5, 0, 0, 3, sma5) >= 2)
            {
               if((dir > 0 && c1 > sma5[1]) || (dir < 0 && c1 < sma5[1]))
               {
                  shouldClose = true;
                  reason = "SMA5 Profit Exit";
               }
            }
         }
      }
   }

   if(shouldClose)
   {
      double netProf = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(g_trade.PositionClose(tk))
      {
         g_slots[idx].lastExitBarTime = curBarTime;
         PrintFormat("[APEX EXIT] %s %s Ticket=%I64u (%s) PnL=%.2f",
                     g_slots[idx].tag, sym, tk, reason, netProf);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "ApexMultiAsset_EA",
                                  sym, tf, tk, (dir > 0 ? "BUY" : "SELL"), reason);
      }
   }
}

//+------------------------------------------------------------------+
//| Evaluate Closed-Bar Sleeve Signal                                |
//+------------------------------------------------------------------+
int EvaluateSleeveSignal(const int idx, const MqlDateTime &dt, double &outSL, double &outTP)
{
   outSL = 0.0;
   outTP = 0.0;
   string sym = g_slots[idx].symbol;
   ENUM_AX_SLEEVE slv = g_slots[idx].sleeve;

   // --- SLEEVE 1: GOLD H1 WPR(10) ---
   if(slv == AX_GOLD_H1)
   {
      if((InpGoldExclHour1 >= 0 && dt.hour == InpGoldExclHour1) ||
         (InpGoldExclHour2 >= 0 && dt.hour == InpGoldExclHour2))
         return(0);
      if(InpGoldSkipWedLate && dt.day_of_week == 3 && dt.hour >= InpGoldWedSkipHour)
         return(0);

      double atr[], wpr[], ema[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(wpr, true); ArraySetAsSeries(ema, true);
      int slopeShift = MathMax(1, InpGoldEMASlopeShift);
      if(CopyBuffer(g_slots[idx].hSignalATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hWPR, 0, 0, 3, wpr) < 2 ||
         CopyBuffer(g_slots[idx].hEMA200, 0, 0, slopeShift + 3, ema) < slopeShift + 2)
         return(0);

      double c1 = iClose(sym, PERIOD_H1, 1);
      double a1 = atr[1];
      if(a1 <= 0.0 || c1 <= 0.0) return(0);
      g_slots[idx].lastATR = a1;

      if(g_slots[idx].allowLong && c1 > ema[1] && ema[1] > ema[1 + slopeShift] && wpr[1] < InpGoldWPRLevel)
      {
         outSL = g_slots[idx].slMult * a1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(1);
      }
      return(0);
   }

   // --- SLEEVE 2A: INDICES H4 RSI(2) ---
   if(slv == AX_IDX_H4_RSI)
   {
      double atr[], e50[], e200[], rsi2[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(e50, true);
      ArraySetAsSeries(e200, true); ArraySetAsSeries(rsi2, true);
      if(CopyBuffer(g_slots[idx].hH4ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH4EMA50, 0, 0, 3, e50) < 2 ||
         CopyBuffer(g_slots[idx].hH4EMA200, 0, 0, 3, e200) < 2 ||
         CopyBuffer(g_slots[idx].hH4RSI2, 0, 0, 3, rsi2) < 2)
         return(0);

      double c1 = iClose(sym, PERIOD_H4, 1);
      double a1 = atr[1];
      if(a1 <= 0.0 || c1 <= 0.0) return(0);
      g_slots[idx].lastATR = a1;

      if(g_slots[idx].allowLong && c1 > e50[1] && e50[1] > e200[1] && rsi2[1] < InpIdxRSI2Oversold)
      {
         outSL = g_slots[idx].slMult * a1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(1);
      }
      return(0);
   }

   // --- SLEEVE 2B: INDICES H4 WPR(10) ---
   if(slv == AX_IDX_H4_WPR)
   {
      double atr[], e50[], e200[], wpr[];
      ArraySetAsSeries(atr, true); ArraySetAsSeries(e50, true);
      ArraySetAsSeries(e200, true); ArraySetAsSeries(wpr, true);
      if(CopyBuffer(g_slots[idx].hH4ATR, 0, 0, 3, atr) < 2 ||
         CopyBuffer(g_slots[idx].hH4EMA50, 0, 0, 3, e50) < 2 ||
         CopyBuffer(g_slots[idx].hH4EMA200, 0, 0, 3, e200) < 2 ||
         CopyBuffer(g_slots[idx].hH4WPR10, 0, 0, 3, wpr) < 2)
         return(0);

      double c1 = iClose(sym, PERIOD_H4, 1);
      double a1 = atr[1];
      if(a1 <= 0.0 || c1 <= 0.0) return(0);
      g_slots[idx].lastATR = a1;

      if(g_slots[idx].allowLong && c1 > e50[1] && e50[1] > e200[1] && wpr[1] < g_slots[idx].wprLevel)
      {
         outSL = g_slots[idx].slMult * a1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(1);
      }
      if(g_slots[idx].allowShort && c1 < e50[1] && e50[1] < e200[1] && wpr[1] > (-100.0 - g_slots[idx].wprLevel))
      {
         outSL = g_slots[idx].slMult * a1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(-1);
      }
      return(0);
   }

   // --- SLEEVE 3: FX NY-OPEN FLUSH REVERSAL ---
   if(slv == AX_FX_NYFLUSH)
   {
      if(dt.hour < InpFXNYStartHour || dt.hour > InpFXNYEndHour)
         return(0);
      int dayKey = dt.year * 10000 + dt.mon * 100 + dt.day;
      if(g_slots[idx].lastTradeDayKey == dayKey)
         return(0);

      double h1atr[], h4e50[], d1atr[], d1e20[];
      ArraySetAsSeries(h1atr, true); ArraySetAsSeries(h4e50, true);
      ArraySetAsSeries(d1atr, true); ArraySetAsSeries(d1e20, true);
      if(CopyBuffer(g_slots[idx].hSignalATR, 0, 0, 3, h1atr) < 2 ||
         CopyBuffer(g_slots[idx].hH4EMA50, 0, 0, 3, h4e50) < 2 ||
         CopyBuffer(g_slots[idx].hD1ATR, 0, 0, 3, d1atr) < 2 ||
         CopyBuffer(g_slots[idx].hD1EMA20, 0, 0, 3, d1e20) < 2)
         return(0);

      double h1o1 = iOpen(sym, PERIOD_H1, 1);
      double h1c1 = iClose(sym, PERIOD_H1, 1);
      double h4c1 = iClose(sym, PERIOD_H4, 1);
      double d1c1 = iClose(sym, PERIOD_D1, 1);
      datetime h1Time1 = iTime(sym, PERIOD_H1, 1);
      MqlDateTime h1dt;
      TimeToStruct(h1Time1, h1dt);
      h1dt.hour = 0; h1dt.min = 0; h1dt.sec = 0;
      datetime day00 = StructToTime(h1dt);
      int dayShift = iBarShift(sym, PERIOD_D1, day00, false);
      double dayOpen = (dayShift >= 0) ? iOpen(sym, PERIOD_D1, dayShift) : iOpen(sym, PERIOD_D1, 0);

      double a1 = h1atr[1], datr1 = d1atr[1];
      if(a1 <= 0.0 || datr1 <= 0.0 || dayOpen <= 0.0) return(0);
      g_slots[idx].lastATR = datr1;

      double mv = h1c1 - dayOpen;
      if(MathAbs(mv) < InpFXNYMinDATR * datr1 || MathAbs(mv) > InpFXNYMaxDATR * datr1)
         return(0);
      if(MathAbs(h1c1 - h1o1) < InpFXNYMinBodyATR * a1)
         return(0);

      bool bull = (h4c1 > h4e50[1]) && (d1c1 > d1e20[1]);
      bool bear = (h4c1 < h4e50[1]) && (d1c1 < d1e20[1]);

      if(mv <= -InpFXNYMinDATR * datr1 && bull && h1c1 > h1o1)
      {
         outSL = g_slots[idx].slMult * datr1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(1);
      }
      if(mv >= InpFXNYMinDATR * datr1 && bear && h1c1 < h1o1)
      {
         outSL = g_slots[idx].slMult * datr1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(-1);
      }
      return(0);
   }

   // --- SLEEVE 4A: FX ASIAN/LONDON H1 OVERSHOOT ---
   if(slv == AX_FX_ASIAN)
   {
      if(dt.hour < InpFXAsianStartHour || dt.hour > InpFXAsianEndHour)
         return(0);

      double mid[], up[], rsi[], adx[], datr[];
      ArraySetAsSeries(mid, true); ArraySetAsSeries(up, true); ArraySetAsSeries(rsi, true);
      ArraySetAsSeries(adx, true); ArraySetAsSeries(datr, true);
      if(CopyBuffer(g_slots[idx].hH1Bands, 0, 0, 3, mid) < 2 ||
         CopyBuffer(g_slots[idx].hH1Bands, 1, 0, 3, up) < 2 ||
         CopyBuffer(g_slots[idx].hH1RSI14, 0, 0, 3, rsi) < 2 ||
         CopyBuffer(g_slots[idx].hH4ADX, 0, 0, 3, adx) < 2 ||
         CopyBuffer(g_slots[idx].hD1ATR, 0, 0, 3, datr) < 2)
         return(0);

      if(adx[1] >= InpFXAsianMaxH4ADX)
         return(0);

      double std1 = up[1] - mid[1];
      double c1   = iClose(sym, PERIOD_H1, 1);
      double da1  = datr[1];
      if(std1 <= 0.0 || da1 <= 0.0) return(0);
      g_slots[idx].lastATR = da1;

      double z1 = (c1 - mid[1]) / std1;
      if(z1 <= -InpFXAsianMinZ && rsi[1] <= InpFXAsianRSILow)
      {
         outSL = g_slots[idx].slMult * da1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(1);
      }
      if(z1 >= InpFXAsianMinZ && rsi[1] >= InpFXAsianRSIHigh)
      {
         outSL = g_slots[idx].slMult * da1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(-1);
      }
      return(0);
   }

   // --- SLEEVE 4B: FX H4 SWING EXHAUSTION + H1 EMA13 ---
   if(slv == AX_FX_H4SWING)
   {
      if(dt.hour < InpFXSwingStartHour || dt.hour > InpFXSwingEndHour)
         return(0);

      double h4mid[], h4up[], h4rsi[], h1ema[], datr[];
      ArraySetAsSeries(h4mid, true); ArraySetAsSeries(h4up, true); ArraySetAsSeries(h4rsi, true);
      ArraySetAsSeries(h1ema, true); ArraySetAsSeries(datr, true);
      if(CopyBuffer(g_slots[idx].hH4Bands, 0, 0, 4, h4mid) < 3 ||
         CopyBuffer(g_slots[idx].hH4Bands, 1, 0, 4, h4up) < 3 ||
         CopyBuffer(g_slots[idx].hH4RSI14, 0, 0, 4, h4rsi) < 3 ||
         CopyBuffer(g_slots[idx].hH1EMA13, 0, 0, 3, h1ema) < 2 ||
         CopyBuffer(g_slots[idx].hD1ATR, 0, 0, 3, datr) < 2)
         return(0);

      double da1 = datr[1];
      if(da1 <= 0.0) return(0);
      g_slots[idx].lastATR = da1;

      bool bullH4 = false, bearH4 = false;
      for(int m = 1; m <= 2; m++)
      {
         double sd = h4up[m] - h4mid[m];
         double cH4 = iClose(sym, PERIOD_H4, m);
         if(sd > 0.0)
         {
            double z = (cH4 - h4mid[m]) / sd;
            if(z <= -InpFXSwingMinZ && h4rsi[m] <= InpFXSwingRSILow) bullH4 = true;
            if(z >=  InpFXSwingMinZ && h4rsi[m] >= InpFXSwingRSIHigh) bearH4 = true;
         }
      }

      double h1o1 = iOpen(sym, PERIOD_H1, 1);
      double h1c1 = iClose(sym, PERIOD_H1, 1);
      if(bullH4 && h1c1 > h1o1 && h1c1 > h1ema[1])
      {
         outSL = g_slots[idx].slMult * da1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(1);
      }
      if(bearH4 && h1c1 < h1o1 && h1c1 < h1ema[1])
      {
         outSL = g_slots[idx].slMult * da1;
         outTP = outSL * g_slots[idx].tpRatio;
         return(-1);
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
      if(PositionGetString(POSITION_COMMENT) == commentTag)
         return(tk);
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
      if((ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         count++;
   }
   return(count);
}

int CountIndexSleevePositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      string cmt = PositionGetString(POSITION_COMMENT);
      if(StringFind(cmt, ":AX_ES") >= 0 || StringFind(cmt, ":AX_NQ") >= 0 ||
         StringFind(cmt, ":AX_AUS") >= 0 || StringFind(cmt, ":AX_UK") >= 0 ||
         StringFind(cmt, ":AX_JP") >= 0)
         count++;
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
   if(tickValue <= 0.0)
      tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0.0 || tickValue <= 0.0) return(0.0);

   double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney   = equity * (riskPct / 100.0);
   double moneyPerLot = (slDistPrice / tickSize) * tickValue;
   if(moneyPerLot <= 0.0 || equity <= 0.0) return(0.0);

   double rawLots = riskMoney / moneyPerLot;
   double cappedMax = MathMin(volMax, InpMaxLotSize);
   double stepped = MathFloor(rawLots / volStep + 1e-9) * volStep;

   if(stepped < volMin)
   {
      double minLotRiskPct = ((volMin * moneyPerLot) / equity) * 100.0;
      if(minLotRiskPct <= InpMaxFallbackRiskPct)
         stepped = volMin;
      else
         return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep + 1e-9) * volStep;
   if(stepped < volMin)
      return(0.0);

   int digits = 0;
   double v = volStep;
   while(digits < 8 && MathAbs(v - MathRound(v)) > 1e-8) { v *= 10.0; digits++; }
   return(NormalizeDouble(stepped, digits));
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

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double startBal = bal - realizedToday;
   if(startBal <= 0.0) return(false);

   outDailyPnLPct = ((realizedToday + floatingMagic) / startBal) * 100.0;
   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

double GetSpreadPips(const string sym, const double pipSize)
{
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || pipSize <= 0.0) return(0.0);
   return((ask - bid) / pipSize);
}

double GetSymbolMinStopDist(const string sym)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   long st = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   return((double)(st + 2) * pt);
}

void UpdateHUD()
{
   double dp = 0.0;
   IsDailyLossLimitHit(dp);
   string acc = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.00 [%s] | Magic=%I64u | Slots=%d | Open=%d/%d | DailyPnL=%.2f%%\n"
      "GoldH1=%s US500=%s USTEC=%s/%s AUS=%s UK=%s | FX_NY=%s FX_ASN=%s FX_SWG=%s",
      InpTradeComment, acc, InpMagicNumber, g_slotCount, CountGlobalPositions(), InpMaxGlobalPositions, dp,
      (InpEnableGoldH1 ? "ON" : "OFF"), (InpEnableUS500H4 ? "ON" : "OFF"),
      (InpEnableUSTECWPR ? "WPR" : "-"), (InpEnableUSTECRSI ? "RSI" : "-"),
      (InpEnableAUS200H4 ? "ON" : "OFF"), (InpEnableUK100H4 ? "ON" : "OFF"),
      (InpEnableFXNYFlush ? "ON" : "OFF"), (InpEnableFXAsian ? "ON" : "OFF"), (InpEnableFXH4Swing ? "ON" : "OFF")
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
