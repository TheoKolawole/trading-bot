//+------------------------------------------------------------------+
//|                                        ICT_Futures_2022_EA.mq5   |
//|   ICT 2022 Mentorship Model for Futures & Index/Gold CFDs (MT5)  |
//|  ONH/ONL + 09:30 ORH/ORL + PDH/PDL Sweep -> MSS -> Retest FVG    |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.10"
#property description "Purpose-built ICT 2022 Mentorship Model EA for Futures & Index/Gold CFDs:"
#property description "Handle/Tick unit engine, NY AM/PM Killzones (auto-skip NY Lunch), ONH/ONL &"
#property description "09:30 Opening Range sweeps, MSS + P/D FVG, high-impact news filter & EOD flatten."

#include <Trade\Trade.mqh>
#include <ICTFutures\ICTFutures_Time.mqh>
#include <ICTFutures\ICTFutures_Structure.mqh>
#include <ICTFutures\ICTFutures_Risk.mqh>
#include <ICTFutures\ICTFutures_NewsFilter.mqh>

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== Instrument Units & Broker Timezone (Auto US DST) ==="
input ENUM_FUT_UNIT_MODE   InpUnitMode              = FUT_UNIT_HANDLES;        // Price Unit (Handles = 1.00 pt, Ticks = TickSize)
input int                  InpBrokerBaseGMTOffset   = 0;                       // Broker Winter GMT Offset (Exness=0, EET=2, NY=-5)
input ENUM_FUT_BROKER_DST  InpBrokerDSTMode         = FUT_DST_NONE;            // Broker DST Mode (Exness=NONE, CME/US=US)

input group "=== Futures Killzones, NY Lunch Filter & EOD Flatten ==="
input bool                 InpUseKillzones          = true;                    // Restrict Setups to Active Futures Killzones
input bool                 InpTradeLondonKZ         = false;                   // Enable London KZ (02:00-05:00 NY; best for Gold)
input int                  InpLondonStartMinNY      = 120;                     // London KZ Start (NY Min of Day: 120 = 02:00)
input int                  InpLondonEndMinNY        = 300;                     // London KZ End (NY Min of Day: 300 = 05:00)
input bool                 InpTradeNYAMKZ           = true;                    // Enable NY AM RTH KZ (09:35-12:00 NY)
input int                  InpNYAMStartMinNY        = 575;                     // NY AM KZ Start (575 = 09:35 NY, skips 09:30 bell spike)
input int                  InpNYAMEndMinNY          = 720;                     // NY AM KZ End (720 = 12:00 NY)
input bool                 InpTradeNYPMKZ           = true;                    // Enable NY PM RTH KZ (13:30-15:45 NY)
input int                  InpNYPMStartMinNY        = 810;                     // NY PM KZ Start (810 = 13:30 NY)
input int                  InpNYPMEndMinNY          = 945;                     // NY PM KZ End (945 = 15:45 NY)
input bool                 InpSkipNYLunch           = true;                    // Strictly Skip NY Lunch Chop (12:00-13:30 NY)
input bool                 InpCancelOutsideKZ       = false;                   // Cancel Unfilled Pending When Killzone Ends
input bool                 InpAvoidFridayLate       = true;                    // Block New Entries Late Friday (NY)
input int                  InpFridayCutoffHourNY    = 14;                      // Friday Cutoff Hour (NY Time, 14 = 2 PM NY)
input bool                 InpFlattenBeforeEOD      = true;                    // Flatten All Positions Before CME/NYSE Close
input int                  InpFlattenHourNY         = 16;                      // EOD Flatten Hour (NY Time)
input int                  InpFlattenMinNY          = 45;                      // EOD Flatten Minute (NY Time)

input group "=== Step 1: Directional Bias (HTF / 08:30 / 09:30 / Midnight) ==="
input ENUM_FUT_BIAS_MODE   InpBiasMode              = FUT_BIAS_HTF_EMA;        // Directional Bias Mode
input ENUM_TIMEFRAMES      InpBiasHTF               = PERIOD_H1;               // HTF Bias Timeframe (H1 for M5, H4 for M15)
input int                  InpBiasFastEMA           = 20;                      // HTF Fast EMA Period
input int                  InpBiasSlowEMA           = 50;                      // HTF Slow EMA Period
input bool                 InpBiasRequireTrend200   = false;                   // HTF: Also Require 200 EMA Alignment

input group "=== Step 2: Futures Liquidity Pools & Sweep Detection ==="
input int                  InpSweepLookbackBars     = 20;                      // Max Closed LTF Bars Back for Liquidity Sweep
input double               InpMinSweepUnits         = 1.0;                     // Min Penetration Beyond Pool (Handles/Ticks)
input bool                 InpSweepRequireReclaim   = false;                   // Require Sweep Candle/Latest Close to Reclaim Pool
input bool                 InpUsePDHL               = true;                    // Liquidity: Previous Day High / Low (PDH/PDL)
input bool                 InpUsePWHL               = true;                    // Liquidity: Previous Week High / Low (PWH/PWL)
input bool                 InpUseOvernightHL        = true;                    // Liquidity: Overnight Globex High / Low (18:00-09:30 NY)
input bool                 InpUseOpeningRangeHL     = true;                    // Liquidity: 09:30-10:00 NY Opening Range (ORH/ORL)
input bool                 InpUseLondonHL           = true;                    // Liquidity: London Session High / Low (02:00-05:00 NY)
input bool                 InpUseNYAMAndLunchHL     = true;                    // Liquidity: NY AM & NY Lunch H/L (for PM session)
input bool                 InpUseSwingLiquidity     = true;                    // Liquidity: Confirmed LTF Fractal Swings
input int                  InpSwingLookbackBars     = 60;                      // Swing Lookback (Closed Bars)
input int                  InpSwingLeft             = 2;                       // Fractal Swing Left Bars
input int                  InpSwingRight            = 2;                       // Fractal Swing Right Bars

input group "=== Step 3: Displacement + MSS + FVG + Premium/Discount ==="
input int                  InpMSSMaxLookbackBars    = 28;                      // Max Bars Back to Locate Opposing MSS Swing
input double               InpMinDispBodyATR        = 0.85;                    // Displacement Candle Min Body (x ATR)
input double               InpMinDispBodyRatio      = 0.50;                    // Displacement Candle Min Body / Range Ratio
input double               InpMinFVGATR             = 0.25;                    // Minimum FVG Size (x ATR)
input double               InpMinFVGUnits           = 2.0;                     // Minimum FVG Size (Handles/Ticks)
input bool                 InpRequirePremiumDisc    = true;                    // Enforce Discount (Buy) / Premium (Sell)
input bool                 InpRequireOTE            = false;                   // Strict OTE Confluence (0.618 - 0.786 Fib)

input group "=== Step 4: Entry Execution, Structural SL & Opposing Liq TP ==="
input ENUM_FUT_ENTRY_STYLE InpEntryStyle            = FUT_ENTRY_RETEST_CLOSE;  // Entry Style (Retest-Close Recommended vs Limit)
input ENUM_FUT_FVG_PRICE   InpFVGEntryPrice         = FUT_FVG_EDGE_25;         // Limit Mode: FVG Entry Level
input int                  InpPendingExpiryBars     = 12;                      // Max Bars to Wait for Retest / Limit Fill
input double               InpInvalidatePreFillRR   = 1.5;                     // Limit Mode: Cancel if Price Runs X R Pre-Fill
input ENUM_FUT_SL_MODE     InpSLMode                = FUT_SL_SWEEP_EXTREME;    // Stop Loss Mode (Sweep Extreme Recommended)
input double               InpSLBufferATR           = 0.25;                    // Extra Buffer Beyond Structural SL (x ATR)
input double               InpSLATRMultiple         = 2.0;                     // SL ATR Multiple (SL_ATR_MULTIPLE mode)
input double               InpMinSLUnits            = 8.0;                     // Minimum Stop Loss (Handles/Ticks)
input double               InpMaxSLUnits            = 100.0;                   // Maximum Stop Loss Cap (Handles/Ticks; 0 = Off)
input double               InpMaxSLATR              = 4.5;                     // Maximum Stop Loss Cap (x ATR; 0 = Off)
input ENUM_FUT_TP_MODE     InpTPMode                = FUT_TP_OPPOSING_LIQUIDITY; // Take Profit Mode
input double               InpDefaultRR             = 2.5;                     // Fallback / Fixed R:R Multiple
input double               InpMinLiquidityRR        = 2.0;                     // Min R:R to Accept Opposing Liquidity Pool
input double               InpMaxLiquidityRR        = 4.0;                     // Max R:R to Accept Opposing Liquidity Pool

input group "=== Trade Management (Partial TP, Break-Even, Trailing) ==="
input bool                 InpUsePartialTP          = true;                    // Close Partial Volume at Trigger R
input double               InpPartialTriggerR       = 1.5;                     // Partial TP Trigger (R)
input double               InpPartialClosePct       = 50.0;                    // Partial Close Percentage (%)
input bool                 InpUseBreakEven          = true;                    // Move SL to Break-Even at Trigger R
input double               InpBETriggerR            = 1.5;                     // Break-Even Trigger (R)
input double               InpBELockR               = 0.10;                    // Break-Even Locked Profit (R)
input bool                 InpUseATRTrail           = false;                   // Enable ATR Trailing Stop
input double               InpTrailStartR           = 2.0;                     // Trailing Activation (R)
input double               InpTrailDistATR          = 1.5;                     // Trailing Distance (x ATR)
input double               InpTrailStepATR          = 0.25;                    // Minimum Trail Step (x ATR)

input group "=== Economic Calendar High-Impact News Filter ==="
input bool                 InpUseNewsFilter         = true;                    // Enable High-Impact News Blackout Filter
input int                  InpNewsMinsBefore        = 30;                      // Blackout Minutes BEFORE News Release
input int                  InpNewsMinsAfter         = 15;                      // Blackout Minutes AFTER News Release
input bool                 InpIncludeMediumNews     = false;                   // Also Block Medium-Impact (Orange) News
input bool                 InpCancelPendingOnNews   = true;                    // Cancel Unfilled Pending / Retest During News
input bool                 InpCloseOpenBeforeNews   = false;                   // Close Open Positions During News Blackout
input string               InpNewsCurrencies        = "";                      // Custom Currencies CSV (Empty = Auto From Symbol)

input group "=== Futures Risk, Prop-Firm Circuit Breakers & Safety ==="
input int                  InpATRPeriod             = 14;                      // LTF ATR Period
input ENUM_FUT_LOT_MODE    InpLotMode               = FUT_LOT_RISK_PERCENT;    // Position Sizing Mode
input double               InpRiskPercent           = 0.75;                    // Risk Per Trade (% Equity)
input double               InpFixedLots             = 0.10;                    // Fixed Contracts / Lots
input double               InpMaxLotSize            = 5.0;                     // Max Contracts / Lots Cap
input double               InpMaxSpreadUnits        = 5.0;                     // Max Spread (Handles/Ticks; 0 = Off)
input double               InpMaxSpreadToSLPct      = 12.0;                    // Max Spread as % of SL Distance (0 = Off)
input int                  InpCooldownBars          = 6;                       // Min LTF Bars Between Entries on Same Symbol
input int                  InpMaxTradesPerDay       = 2;                       // Max Entries Per Day on This Symbol
input int                  InpMaxConsecLossesDay    = 2;                       // Pause Symbol After N Consecutive Losses Today
input int                  InpMaxPortfolioPositions = 2;                       // Max Simultaneous Open Positions (This Magic)
input double               InpMaxDailyLossPct       = 2.0;                     // Daily Account Loss Circuit Breaker (%, 0 = Off)
input double               InpDailyProfitLockPct    = 0.0;                     // Optional Prop-Firm Daily Profit Lock (%, 0 = Off)
input ulong                InpMaxSlippagePoints     = 50;                      // Max Deviation / Slippage (Points)
input bool                 InpAllowLiveTrading      = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong                InpMagicNumber           = 640200;                  // EA Magic Number (Unique for Futures ICT 2022)
input string               InpTradeComment          = "ICT_Fut_2022";          // Order Comment
input bool                 InpDrawVisuals           = true;                    // Draw FVG/MSS/Sweep on Chart
input bool                 InpShowChartHUD          = true;                    // Display Status HUD on Chart

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade          g_trade;
SFUT_TimeConfig g_tcfg;
CFUT_NewsFilter g_news;

int             g_hATR       = INVALID_HANDLE;
int             g_hBiasFast  = INVALID_HANDLE;
int             g_hBiasSlow  = INVALID_HANDLE;
int             g_hBiasTrend = INVALID_HANDLE;

double          g_unitSize          = 1.0;
double          g_lastATR           = 0.0;
datetime        g_lastBarTime       = 0;
datetime        g_lastHudTime       = 0;
datetime        g_lastEntryBarTime  = 0;
datetime        g_lastSetupFVGTime  = 0;
datetime        g_pendingExpiryTime = 0;
bool            g_dailyHalted       = false;
string          g_haltReason        = "";

SFUT_Setup      g_activeRetest;
int             g_retestBarsWaited  = 0;
ulong           g_partialDoneTickets[];

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   long tradeMode = AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(tradeMode == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveTrading)
   {
      Print("[SAFETY BLOCK] Real/Live account detected while InpAllowLiveTrading=false.");
      return(INIT_FAILED);
   }

   if(!InpUsePDHL && !InpUsePWHL && !InpUseOvernightHL && !InpUseOpeningRangeHL &&
      !InpUseLondonHL && !InpUseNYAMAndLunchHL && !InpUseSwingLiquidity)
   {
      Print("[CONFIG ERROR] Enable at least one liquidity pool.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpSwingLeft < 1 || InpSwingRight < 1 || InpDefaultRR <= 0.0)
   {
      Print("[CONFIG ERROR] Invalid ATR, swing, or R:R parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if((InpBiasMode == FUT_BIAS_HTF_EMA || InpBiasMode == FUT_BIAS_HTF_AND_0830) &&
      (PeriodSeconds(InpBiasHTF) <= PeriodSeconds(_Period) || InpBiasFastEMA <= 0 || InpBiasSlowEMA <= InpBiasFastEMA))
   {
      Print("[CONFIG ERROR] Invalid HTF bias timeframe or EMA periods.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLotMode == FUT_LOT_RISK_PERCENT && (InpRiskPercent <= 0.0 || InpRiskPercent > 5.0))
   {
      Print("[CONFIG ERROR] InpRiskPercent must be in (0, 5.0].");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_tcfg.brokerBaseGMTOffset = InpBrokerBaseGMTOffset;
   g_tcfg.brokerDSTMode       = InpBrokerDSTMode;
   g_unitSize                 = FUT_GetUnitSize(_Symbol, InpUnitMode);

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   g_hATR = iATR(_Symbol, _Period, InpATRPeriod);
   if(g_hATR == INVALID_HANDLE)
   {
      PrintFormat("[INIT ERROR] Failed to create ATR handle. Error=%d", GetLastError());
      return(INIT_FAILED);
   }

   if(InpBiasMode == FUT_BIAS_HTF_EMA || InpBiasMode == FUT_BIAS_HTF_AND_0830)
   {
      g_hBiasFast = iMA(_Symbol, InpBiasHTF, InpBiasFastEMA, 0, MODE_EMA, PRICE_CLOSE);
      g_hBiasSlow = iMA(_Symbol, InpBiasHTF, InpBiasSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
      if(InpBiasRequireTrend200)
         g_hBiasTrend = iMA(_Symbol, InpBiasHTF, 200, 0, MODE_EMA, PRICE_CLOSE);

      if(g_hBiasFast == INVALID_HANDLE || g_hBiasSlow == INVALID_HANDLE ||
         (InpBiasRequireTrend200 && g_hBiasTrend == INVALID_HANDLE))
      {
         ReleaseHandles();
         return(INIT_FAILED);
      }
   }

   ZeroMemory(g_activeRetest);
   g_activeRetest.valid = false;
   g_lastBarTime = iTime(_Symbol, _Period, 0);

   g_news.Init(_Symbol, InpUseNewsFilter, InpNewsMinsBefore, InpNewsMinsAfter,
               InpIncludeMediumNews, InpNewsCurrencies);

   PrintFormat("[INIT OK] %s v1.10 | %s %s | Unit=%.4f | Bias=%s | Style=%s | News=%d(-%d/+%dm) | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period), g_unitSize,
               EnumToString(InpBiasMode), EnumToString(InpEntryStyle),
               (int)InpUseNewsFilter, InpNewsMinsBefore, InpNewsMinsAfter, InpMagicNumber);

   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   ReleaseHandles();
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      Comment("");
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

void ReleaseHandles()
{
   if(g_hATR       != INVALID_HANDLE) { IndicatorRelease(g_hATR);       g_hATR       = INVALID_HANDLE; }
   if(g_hBiasFast  != INVALID_HANDLE) { IndicatorRelease(g_hBiasFast);  g_hBiasFast  = INVALID_HANDLE; }
   if(g_hBiasSlow  != INVALID_HANDLE) { IndicatorRelease(g_hBiasSlow);  g_hBiasSlow  = INVALID_HANDLE; }
   if(g_hBiasTrend != INVALID_HANDLE) { IndicatorRelease(g_hBiasTrend); g_hBiasTrend = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   if(Bars(_Symbol, _Period) < MathMax(InpSwingLookbackBars, 80))
      return;

   // 1. Mandatory EOD Flatten
   if(InpFlattenBeforeEOD)
   {
      MqlDateTime nyNow;
      TimeToStruct(FUT_BrokerToNY(TimeCurrent(), g_tcfg), nyNow);
      int mNow  = FUT_NYMinutesOfDay(nyNow);
      int mFlat = InpFlattenHourNY * 60 + InpFlattenMinNY;
      if(mNow >= mFlat && mNow < (18 * 60))
      {
         g_activeRetest.valid = false;
         if(FUT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0 ||
            FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
         {
            FUT_FlattenSymbolEOD(g_trade, _Symbol, InpMagicNumber, "Pre-Close EOD Flatten");
         }
         return;
      }
   }

   // 1b. High-Impact News Blackout Protection
   if(InpUseNewsFilter && (InpCancelPendingOnNews || InpCloseOpenBeforeNews))
   {
      string newsEv = "";
      if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
      {
         if(InpCancelPendingOnNews)
         {
            g_activeRetest.valid = false;
            if(FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
               FUT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "News: " + newsEv);
         }
         if(InpCloseOpenBeforeNews && FUT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0)
            FUT_FlattenSymbolEOD(g_trade, _Symbol, InpMagicNumber, "News: " + newsEv);
      }
   }

   // 2. Manage Open Positions
   FUT_ManageOpenPositions(g_trade, _Symbol, InpMagicNumber,
                           InpUsePartialTP, InpPartialTriggerR, InpPartialClosePct,
                           InpUseBreakEven, InpBETriggerR, InpBELockR,
                           InpUseATRTrail, g_lastATR, InpTrailStartR, InpTrailDistATR, InpTrailStepATR,
                           g_partialDoneTickets);

   // 3. Manage Pending Orders
   if(FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
   {
      if(InpCancelOutsideKZ && InpUseKillzones)
      {
         MqlDateTime nyCur;
         TimeToStruct(FUT_BrokerToNY(TimeCurrent(), g_tcfg), nyCur);
         if(GetActiveKZ(nyCur) == 0)
            FUT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "Killzone ended");
      }
      if(g_pendingExpiryTime == 0 && InpPendingExpiryBars > 0)
      {
         for(int i = OrdersTotal() - 1; i >= 0; i--)
         {
            ulong t = OrderGetTicket(i);
            if(t == 0) continue;
            if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
            if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
            datetime setupT = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
            g_pendingExpiryTime = setupT + (datetime)(InpPendingExpiryBars * PeriodSeconds(_Period));
            break;
         }
      }
      FUT_ManagePendingInvalidation(g_trade, _Symbol, InpMagicNumber,
                                    InpInvalidatePreFillRR, g_pendingExpiryTime);
   }

   // 4. Closed-Bar Evaluation
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == 0) return;

   if(g_lastBarTime == 0)
   {
      g_lastBarTime = currentBarTime;
      return;
   }

   if(currentBarTime != g_lastBarTime)
   {
      g_lastBarTime = currentBarTime;
      OnNewBar();
      g_lastHudTime = 0;
   }

   if(InpShowChartHUD && !MQLInfoInteger(MQL_OPTIMIZATION))
   {
      datetime now = TimeLocal();
      if(now - g_lastHudTime >= 5)
      {
         g_lastHudTime = now;
         UpdateChartHUD();
      }
   }
}

int GetActiveKZ(const MqlDateTime &ny)
{
   return(FUT_GetKillzoneId(ny,
                            InpTradeLondonKZ, InpLondonStartMinNY, InpLondonEndMinNY,
                            InpTradeNYAMKZ,   InpNYAMStartMinNY,   InpNYAMEndMinNY,
                            InpTradeNYPMKZ,   InpNYPMStartMinNY,   InpNYPMEndMinNY,
                            InpSkipNYLunch));
}

int EvaluateBias2022(const datetime refBrokerTime)
{
   if(InpBiasMode == FUT_BIAS_NONE)
      return(0);

   int htfBias = 0;
   if(InpBiasMode == FUT_BIAS_HTF_EMA || InpBiasMode == FUT_BIAS_HTF_AND_0830)
   {
      if(Bars(_Symbol, InpBiasHTF) < (InpBiasRequireTrend200 ? 205 : InpBiasSlowEMA + 5))
         return(99);

      double f[], s[];
      ArraySetAsSeries(f, true);
      ArraySetAsSeries(s, true);
      if(CopyBuffer(g_hBiasFast, 0, 0, 3, f) < 3 || CopyBuffer(g_hBiasSlow, 0, 0, 3, s) < 3)
         return(99);

      if(f[1] > s[1])      htfBias = 1;
      else if(f[1] < s[1]) htfBias = -1;
      else                 return(99);

      if(InpBiasRequireTrend200)
      {
         double tr[];
         ArraySetAsSeries(tr, true);
         if(CopyBuffer(g_hBiasTrend, 0, 0, 3, tr) < 3) return(99);
         if(htfBias > 0 && s[1] <= tr[1]) return(99);
         if(htfBias < 0 && s[1] >= tr[1]) return(99);
      }
   }

   int openBias = 0;
   if(InpBiasMode == FUT_BIAS_NY_MIDNIGHT || InpBiasMode == FUT_BIAS_NY_0830_OPEN ||
      InpBiasMode == FUT_BIAS_NY_0930_OPEN || InpBiasMode == FUT_BIAS_HTF_AND_0830)
   {
      int targetMin = 0;
      if(InpBiasMode == FUT_BIAS_NY_0830_OPEN || InpBiasMode == FUT_BIAS_HTF_AND_0830) targetMin = 8 * 60 + 30;
      else if(InpBiasMode == FUT_BIAS_NY_0930_OPEN)                                   targetMin = 9 * 60 + 30;

      double refOpen = FUT_GetNYReferenceOpen(_Symbol, _Period, refBrokerTime, g_tcfg, targetMin);
      double cl1     = iClose(_Symbol, _Period, 1);
      if(refOpen <= 0.0 || cl1 <= 0.0) return(99);
      openBias = (cl1 < refOpen) ? 1 : ((cl1 > refOpen) ? -1 : 99);
   }

   if(InpBiasMode == FUT_BIAS_HTF_EMA)      return(htfBias);
   if(InpBiasMode == FUT_BIAS_HTF_AND_0830) return((htfBias == openBias && htfBias != 0) ? htfBias : 99);
   return(openBias);
}

//+------------------------------------------------------------------+
//| Closed-Bar Pipeline                                              |
//+------------------------------------------------------------------+
void OnNewBar()
{
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, 3, atrBuf) < 3 || atrBuf[1] <= 0.0)
      return;
   g_lastATR = atrBuf[1];

   datetime closedBarTime = iTime(_Symbol, _Period, 1);
   MqlDateTime nyBar1;
   TimeToStruct(FUT_BrokerToNY(closedBarTime, g_tcfg), nyBar1);

   if(g_activeRetest.valid)
      ProcessRetestConfirmation(g_lastATR);

   int kzId = GetActiveKZ(nyBar1);
   if(InpUseKillzones && kzId == 0) return;
   if(InpAvoidFridayLate && nyBar1.day_of_week == 5 && nyBar1.hour >= InpFridayCutoffHourNY)
      return;

   if(FUT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0 ||
      FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
      return;

   if(InpMaxPortfolioPositions > 0 && FUT_CountPortfolioPositions(InpMagicNumber) >= InpMaxPortfolioPositions)
      return;

   if(InpCooldownBars > 0 && g_lastEntryBarTime > 0)
   {
      int barsSince = Bars(_Symbol, _Period, g_lastEntryBarTime, g_lastBarTime) - 1;
      if(barsSince < InpCooldownBars) return;
   }

   int tradesToday = 0, consecLosses = 0;
   FUT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);
   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay) return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay) return;

   double dailyPnLPct = 0.0;
   string haltReason  = "";
   if(FUT_IsDailyGuardTriggered(InpMaxDailyLossPct, InpDailyProfitLockPct, dailyPnLPct, haltReason))
   {
      g_dailyHalted = true;
      g_haltReason  = haltReason;
      PrintFormat("[FUT22 GUARD %s] Daily P&L %.2f%% triggered. Blocking new entries.", haltReason, dailyPnLPct);
      return;
   }
   g_dailyHalted = false;
   g_haltReason  = "";

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   string activeNews = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), activeNews))
   {
      PrintFormat("[FUT22 NEWS BLOCK] Skipping new setup during %s.", activeNews);
      return;
   }

   int bias = EvaluateBias2022(closedBarTime);
   if(bias == 99) return;

   SFUT_LiquidityPool pools[];
   int poolCount = FUT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                                             InpUsePDHL, InpUsePWHL, InpUseOvernightHL, InpUseOpeningRangeHL,
                                             InpUseLondonHL, InpUseNYAMAndLunchHL,
                                             InpUseSwingLiquidity, InpSwingLookbackBars,
                                             InpSwingLeft, InpSwingRight, pools);
   if(poolCount == 0) return;

   SFUT_Setup setup;
   ZeroMemory(setup);
   setup.valid = false;

   int dirs[2] = {1, -1};
   for(int d = 0; d < 2 && !setup.valid; d++)
   {
      int dir = dirs[d];
      if(bias != 0 && bias != dir) continue;

      SFUT_SweepEvent sweep;
      if(!FUT_DetectLiquiditySweep(_Symbol, _Period, pools, InpSweepLookbackBars,
                                   InpMinSweepUnits * g_unitSize, InpSweepRequireReclaim, dir, sweep))
         continue;

      for(int fvgBar = 1; fvgBar <= 2; fvgBar++)
      {
         if(sweep.sweepBarIndex < fvgBar + 1) continue;

         SFUT_FVG fvg;
         if(!FUT_DetectFVGAtBar(_Symbol, _Period, fvgBar, dir, g_lastATR, g_unitSize,
                                InpMinFVGATR, InpMinFVGUnits, InpMinDispBodyATR, InpMinDispBodyRatio, fvg))
            continue;

         if(fvg.thirdBarTime == g_lastSetupFVGTime)
            continue;

         double mssLevel = 0.0;
         if(!FUT_ConfirmMSS(_Symbol, _Period, dir, fvgBar, InpMSSMaxLookbackBars,
                            InpSwingLeft, InpSwingRight, mssLevel))
            continue;

         double legExtreme = (dir > 0) ? iHigh(_Symbol, _Period, 1) : iLow(_Symbol, _Period, 1);
         for(int k = 1; k <= fvgBar + 1; k++)
         {
            if(dir > 0 && iHigh(_Symbol, _Period, k) > legExtreme) legExtreme = iHigh(_Symbol, _Period, k);
            if(dir < 0 && iLow(_Symbol,  _Period, k) < legExtreme) legExtreme = iLow(_Symbol,  _Period, k);
         }

         double rangeLow  = (dir > 0) ? sweep.sweepExtreme : legExtreme;
         double rangeHigh = (dir > 0) ? legExtreme         : sweep.sweepExtreme;

         double plannedEntry = GetFVGEntryPrice2022(fvg);
         if(!FUT_CheckDealingRange(dir, plannedEntry, rangeLow, rangeHigh, InpRequirePremiumDisc, InpRequireOTE))
            continue;

         setup.valid        = true;
         setup.direction    = dir;
         setup.setupTime    = closedBarTime;
         setup.mssLevel     = mssLevel;
         setup.sweepLevel   = sweep.sweptLevel;
         setup.sweepExtreme = sweep.sweepExtreme;
         setup.sweepLabel   = sweep.poolLabel;
         setup.rangeLow     = rangeLow;
         setup.rangeHigh    = rangeHigh;
         setup.fvg          = fvg;
         break;
      }
   }

   if(!setup.valid) return;

   g_lastSetupFVGTime = setup.fvg.thirdBarTime;
   datetime expiryTime = (InpPendingExpiryBars > 0)
                         ? (TimeCurrent() + (datetime)(InpPendingExpiryBars * PeriodSeconds(_Period)))
                         : 0;

   FUT_DrawSetupVisuals("F22", setup, (expiryTime > 0 ? expiryTime : TimeCurrent() + 3600), InpDrawVisuals);

   if(InpEntryStyle == FUT_ENTRY_RETEST_CLOSE)
   {
      g_activeRetest      = setup;
      g_retestBarsWaited  = 0;
      g_pendingExpiryTime = expiryTime;
      PrintFormat("[FUT22 ARMED] %s %s | KZ=%s | Sweep=%s(%.2f) | MSS=%.2f | FVG=[%.2f..%.2f]",
                  (setup.direction > 0 ? "BUY" : "SELL"), _Symbol, FUT_KillzoneName(kzId),
                  setup.sweepLabel, setup.sweepLevel, setup.mssLevel,
                  setup.fvg.zoneLow, setup.fvg.zoneHigh);
      return;
   }

   SubmitOrder(setup, pools, g_lastATR, expiryTime, false);
}

void ProcessRetestConfirmation(const double atrVal)
{
   g_retestBarsWaited++;
   if(g_retestBarsWaited > InpPendingExpiryBars ||
      (g_pendingExpiryTime > 0 && TimeCurrent() >= g_pendingExpiryTime))
   {
      g_activeRetest.valid = false;
      return;
   }
   if(FUT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0)
   {
      g_activeRetest.valid = false;
      return;
   }

   double o1 = iOpen(_Symbol, _Period, 1);
   double h1 = iHigh(_Symbol, _Period, 1);
   double l1 = iLow(_Symbol,  _Period, 1);
   double c1 = iClose(_Symbol, _Period, 1);
   int dir   = g_activeRetest.direction;

   if((dir > 0 && (c1 < g_activeRetest.fvg.zoneLow  || l1 < g_activeRetest.sweepExtreme)) ||
      (dir < 0 && (c1 > g_activeRetest.fvg.zoneHigh || h1 > g_activeRetest.sweepExtreme)))
   {
      g_activeRetest.valid = false;
      return;
   }

   bool retested = false;
   if(dir > 0 && l1 <= g_activeRetest.fvg.zoneHigh && c1 > o1 && c1 > g_activeRetest.fvg.zoneLow)
      retested = true;
   if(dir < 0 && h1 >= g_activeRetest.fvg.zoneLow && c1 < o1 && c1 < g_activeRetest.fvg.zoneHigh)
      retested = true;

   if(!retested) return;

   string newsEv = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
   {
      PrintFormat("[FUT22 NEWS BLOCK] Retest skipped during %s.", newsEv);
      if(InpCancelPendingOnNews) g_activeRetest.valid = false;
      return;
   }

   SFUT_LiquidityPool pools[];
   FUT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, InpUsePWHL, InpUseOvernightHL, InpUseOpeningRangeHL,
                             InpUseLondonHL, InpUseNYAMAndLunchHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools);

   SubmitOrder(g_activeRetest, pools, atrVal, 0, true);
   g_activeRetest.valid = false;
}

double GetFVGEntryPrice2022(const SFUT_FVG &fvg)
{
   if(InpFVGEntryPrice == FUT_FVG_CE_50) return(fvg.cePrice);
   if(InpFVGEntryPrice == FUT_FVG_EDGE_25)
   {
      double span = fvg.zoneHigh - fvg.zoneLow;
      return((fvg.direction > 0) ? (fvg.zoneHigh - span * 0.25) : (fvg.zoneLow + span * 0.25));
   }
   return((fvg.direction > 0) ? fvg.zoneHigh : fvg.zoneLow);
}

void SubmitOrder(const SFUT_Setup &setup, const SFUT_LiquidityPool &pools[],
                 const double atrVal, const datetime expiryTime, const bool forceMarket)
{
   int    digits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop = FUT_GetMinStopDistance(_Symbol);
   if(ask <= 0.0 || bid <= 0.0) return;

   int dir = setup.direction;
   double desiredEntry = NormalizeDouble(GetFVGEntryPrice2022(setup.fvg), digits);

   bool useMarket = forceMarket;
   double entryPrice = desiredEntry;

   if(!useMarket)
   {
      if(dir > 0)
      {
         if(desiredEntry <= ask - minStop) entryPrice = desiredEntry;
         else if(ask > setup.fvg.zoneLow && ask <= setup.fvg.zoneHigh + atrVal * 0.15) { useMarket = true; entryPrice = ask; }
         else return;
      }
      else
      {
         if(desiredEntry >= bid + minStop) entryPrice = desiredEntry;
         else if(bid < setup.fvg.zoneHigh && bid >= setup.fvg.zoneLow - atrVal * 0.15) { useMarket = true; entryPrice = bid; }
         else return;
      }
   }
   else
   {
      entryPrice = (dir > 0) ? ask : bid;
   }

   double slBuf   = atrVal * InpSLBufferATR;
   double slPrice = 0.0;
   if(InpSLMode == FUT_SL_SWEEP_EXTREME)
      slPrice = (dir > 0) ? (setup.sweepExtreme - slBuf) : (setup.sweepExtreme + slBuf);
   else if(InpSLMode == FUT_SL_FVG_CANDLE1)
      slPrice = (dir > 0) ? (setup.fvg.candle1Low - slBuf) : (setup.fvg.candle1High + slBuf);
   else
      slPrice = (dir > 0) ? (entryPrice - atrVal * InpSLATRMultiple) : (entryPrice + atrVal * InpSLATRMultiple);

   double slDist = (dir > 0) ? (entryPrice - slPrice) : (slPrice - entryPrice);
   if(slDist <= 0.0) return;

   double minSLDist = MathMax(InpMinSLUnits * g_unitSize, minStop);
   if(slDist < minSLDist) slDist = minSLDist;

   if(InpMaxSLUnits > 0.0 && slDist > (InpMaxSLUnits * g_unitSize))
   {
      PrintFormat("[FUT22 SKIP] SL %.1f units > MaxSLUnits %.1f.", slDist / g_unitSize, InpMaxSLUnits);
      return;
   }
   if(InpMaxSLATR > 0.0 && slDist > (atrVal * InpMaxSLATR))
   {
      PrintFormat("[FUT22 SKIP] SL %.2fx ATR > MaxSLATR %.2f.", slDist / atrVal, InpMaxSLATR);
      return;
   }

   slPrice = NormalizeDouble((dir > 0) ? (entryPrice - slDist) : (entryPrice + slDist), digits);

   double spreadUnits = FUT_GetSpreadInUnits(_Symbol, g_unitSize);
   if(InpMaxSpreadUnits > 0.0 && spreadUnits > InpMaxSpreadUnits) return;
   double slUnits = slDist / g_unitSize;
   if(InpMaxSpreadToSLPct > 0.0 && slUnits > 0.0 && ((spreadUnits / slUnits) * 100.0) > InpMaxSpreadToSLPct)
      return;

   double tpDist = slDist * InpDefaultRR;
   string tpTag  = "RR";
   if(InpTPMode == FUT_TP_OPPOSING_LIQUIDITY)
   {
      double liqTarget = FUT_FindOpposingLiquidityTarget(dir, entryPrice, slDist,
                                                         InpMinLiquidityRR, InpMaxLiquidityRR, pools);
      if(liqTarget > 0.0)
      {
         tpDist = MathAbs(liqTarget - entryPrice);
         tpTag  = "LIQ";
      }
   }
   if(tpDist < minStop) tpDist = minStop;
   double tpPrice = NormalizeDouble((dir > 0) ? (entryPrice + tpDist) : (entryPrice - tpDist), digits);

   double lots = FUT_CalculateLotSize(_Symbol, InpLotMode, InpRiskPercent, InpFixedLots, InpMaxLotSize, slDist);
   if(lots <= 0.0) return;

   ENUM_ORDER_TYPE mOrder = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!FUT_CheckFreeMargin(mOrder, _Symbol, lots, entryPrice, 0.85)) return;

   bool ok = false;
   if(useMarket)
   {
      ok = (dir > 0) ? g_trade.Buy(lots, _Symbol, ask, slPrice, tpPrice, InpTradeComment)
                     : g_trade.Sell(lots, _Symbol, bid, slPrice, tpPrice, InpTradeComment);
   }
   else
   {
      ok = (dir > 0) ? g_trade.BuyLimit(lots, entryPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, InpTradeComment)
                     : g_trade.SellLimit(lots, entryPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, InpTradeComment);
      if(ok) g_pendingExpiryTime = expiryTime;
   }

   if(ok)
   {
      g_lastEntryBarTime = g_lastBarTime;
      PrintFormat("[FUT22 %s OK] %s %.2f %s @ %.2f | SL=%.2f (%.1fu) | TP=%.2f (%s %.2fR) | Sweep=%s | MSS=%.2f | Ret=%u",
                  (useMarket ? "MKT" : "LIMIT"), (dir > 0 ? "BUY" : "SELL"), lots, _Symbol,
                  entryPrice, slPrice, slUnits, tpPrice, tpTag, tpDist / slDist,
                  setup.sweepLabel, setup.mssLevel, g_trade.ResultRetcode());
   }
   else
   {
      PrintFormat("[FUT22 ERR] %s %.2f %s @ %.2f | Ret=%u (%s)",
                  (dir > 0 ? "BUY" : "SELL"), lots, _Symbol, entryPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
   }
}

void UpdateChartHUD()
{
   MqlDateTime ny;
   TimeToStruct(FUT_BrokerToNY(TimeCurrent(), g_tcfg), ny);
   int kzId = GetActiveKZ(ny);
   int bias = EvaluateBias2022(TimeCurrent());
   string biasStr = (bias == 1) ? "BULL" : ((bias == -1) ? "BEAR" : ((bias == 0) ? "BOTH" : "CONFLICT"));

   int tradesToday = 0, consecLosses = 0;
   FUT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   string reason = "";
   FUT_IsDailyGuardTriggered(InpMaxDailyLossPct, InpDailyProfitLockPct, dailyPnLPct, reason);

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.10 [%s] | %s %s (Unit=%.2f)\n"
      "NY Time: %02d:%02d (%s) | KZ: %s | Bias: %s | EOD Flat: %02d:%02d\n"
      "News: %s\n"
      "ATR: %.1f u | Spread: %.2f u | Pending: %d | Open: %d\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period), g_unitSize,
      ny.hour, ny.min, (FUT_IsNewYorkDST_UTC(FUT_BrokerToUTC(TimeCurrent(), g_tcfg)) ? "EDT" : "EST"),
      FUT_KillzoneName(kzId), biasStr, InpFlattenHourNY, InpFlattenMinNY,
      g_news.GetHUDStatus(TimeCurrent()),
      (g_unitSize > 0.0 ? g_lastATR / g_unitSize : 0.0),
      FUT_GetSpreadInUnits(_Symbol, g_unitSize),
      FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber),
      FUT_CountSymbolPositions(_Symbol, InpMagicNumber),
      tradesToday, InpMaxTradesPerDay, consecLosses, InpMaxConsecLossesDay,
      dailyPnLPct, (g_dailyHalted ? "[" + g_haltReason + "]" : "[ACTIVE]")
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
