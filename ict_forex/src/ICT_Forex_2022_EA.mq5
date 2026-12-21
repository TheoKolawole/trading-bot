//+------------------------------------------------------------------+
//|                                     ICT_Forex_2022_EA.mq5   |
//|         ICT 2022 Mentorship Model Automated Trading EA (MT5)     |
//|  HTF Bias + Liquidity Sweep -> Displacement + MSS -> P/D FVG/OTE |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.10"
#property description "Strict non-repainting ICT 2022 Mentorship Model EA: HTF/Midnight bias,"
#property description "Killzone filtering (auto US DST), PDH/PDL/PWH/PWL/Asian/London/Swing"
#property description "liquidity sweeps, displacement MSS, P/D FVG entries, high-impact news filter & risk guards."

#include <Trade\Trade.mqh>
#include <ICTForex\ICTForex_Time.mqh>
#include <ICTForex\ICTForex_Structure.mqh>
#include <ICTForex\ICTForex_Risk.mqh>
#include <ICTForex\ICTForex_Visuals.mqh>
#include <ICTForex\ICTForex_NewsFilter.mqh>

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== Broker Timezone -> America/New_York (Auto US DST) ==="
input int                  InpBrokerBaseGMTOffset   = 0;                       // Broker Winter GMT Offset (Exness = 0, EET = 2)
input ENUM_BROKER_DST_MODE InpBrokerDSTMode         = BROKER_DST_NONE;         // Broker Server DST Mode (Exness = NONE)

input group "=== ICT Killzones (America/New_York Local Time) ==="
input bool                 InpUseKillzones          = true;                    // Restrict New Setups to Active ICT Killzones
input bool                 InpTradeLondonKZ         = true;                    // Enable London Killzone (02:00 - 05:00 NY)
input int                  InpLondonStartHourNY     = 2;                       // London KZ Start Hour (NY)
input int                  InpLondonEndHourNY       = 5;                       // London KZ End Hour (NY)
input bool                 InpTradeNYAMKZ           = true;                    // Enable NY AM Killzone (07:00 - 11:00 NY)
input int                  InpNYAMStartHourNY       = 7;                       // NY AM KZ Start Hour (NY)
input int                  InpNYAMEndHourNY         = 11;                      // NY AM KZ End Hour (NY)
input bool                 InpTradeNYPMKZ           = false;                   // Enable NY PM Killzone (13:30 - 16:00 NY)
input bool                 InpCancelOutsideKZ       = false;                   // Cancel Unfilled Pending Orders When KZ Ends
input bool                 InpAvoidFridayLate       = true;                    // Block New Entries After Friday Cutoff (NY)
input int                  InpFridayCutoffHourNY    = 12;                      // Friday Cutoff Hour (NY Time, 12 = Noon NY)

input group "=== Step 1: Higher-Timeframe Directional Bias ==="
input ENUM_ICT_BIAS_MODE   InpBiasMode              = ICT_BIAS_HTF_EMA;        // Directional Bias Mode
input ENUM_TIMEFRAMES      InpBiasHTF               = PERIOD_H1;               // HTF Bias Timeframe (H1 for M5, H4 for M15)
input int                  InpBiasFastEMA           = 20;                      // HTF Fast EMA Period
input int                  InpBiasSlowEMA           = 50;                      // HTF Slow EMA Period
input bool                 InpBiasRequireTrend200   = false;                   // HTF: Also Require 200 EMA Alignment

input group "=== Step 2: Key Liquidity Pools & Sweep Detection ==="
input int                  InpSweepLookbackBars     = 20;                      // Max Closed LTF Bars Back for Liquidity Sweep
input double               InpMinSweepPips          = 0.5;                     // Min Sweep Penetration Beyond Pool (Pips)
input bool                 InpSweepRequireReclaim   = false;                   // Require Sweep Candle/Latest Close to Reclaim Pool
input bool                 InpUsePDHL               = true;                    // Liquidity Pool: Previous Day High / Low (PDH/PDL)
input bool                 InpUsePWHL               = true;                    // Liquidity Pool: Previous Week High / Low (PWH/PWL)
input bool                 InpUseAsianHL            = true;                    // Liquidity Pool: Asian Session High / Low (20-00 NY)
input bool                 InpUseLondonHL           = true;                    // Liquidity Pool: London Session High / Low (02-05 NY)
input bool                 InpUseSwingLiquidity     = true;                    // Liquidity Pool: Confirmed LTF Swing Highs / Lows
input int                  InpSwingLookbackBars     = 60;                      // Swing Liquidity Lookback (Closed Bars)
input int                  InpSwingLeft             = 2;                       // Fractal Swing Left Bars
input int                  InpSwingRight            = 2;                       // Fractal Swing Right Bars

input group "=== Step 3: Displacement + MSS + FVG + Premium/Discount ==="
input int                  InpMSSMaxLookbackBars    = 28;                      // Max Bars Back to Locate Opposing MSS Swing
input double               InpMinDispBodyATR        = 0.90;                    // Displacement Middle Candle Min Body (x ATR)
input double               InpMinDispBodyRatio      = 0.50;                    // Displacement Candle Min Body / Range Ratio
input double               InpMinFVGATR             = 0.25;                    // Minimum FVG Size (x ATR)
input double               InpMinFVGPips            = 1.5;                     // Minimum FVG Size (Pips)
input bool                 InpRequirePremiumDisc    = true;                    // Enforce Discount (<50% Buy) / Premium (>50% Sell)
input bool                 InpRequireOTE            = false;                   // Strict OTE Confluence (0.618 - 0.786 Fib Zone)

input group "=== Step 4: Entry Execution, SL & Opposing Liquidity TP ==="
input ENUM_ICT_ENTRY_STYLE InpEntryStyle            = ICT_ENTRY_LIMIT_ORDER;   // Entry Style (Limit into FVG vs Retest Close)
input ENUM_ICT_FVG_PRICE   InpFVGEntryPrice         = ICT_FVG_EDGE_25;         // FVG Entry Price (Edge / 25% Inside / 50% CE)
input int                  InpPendingExpiryBars     = 12;                      // Expire Unfilled Limit / Retest After N Bars
input double               InpInvalidatePreFillRR   = 1.5;                     // Cancel Unfilled Limit if Price Runs X R Pre-Fill
input ENUM_ICT_SL_MODE     InpSLMode                = ICT_SL_SWEEP_EXTREME;    // Stop Loss Placement (Sweep Extreme / FVG C1 / ATR)
input double               InpSLBufferATR           = 0.25;                    // Extra Buffer Beyond Structural SL (x ATR)
input double               InpSLATRMultiple         = 2.0;                     // SL ATR Multiple (for SL_ATR_MULTIPLE mode)
input double               InpMinSLPips             = 8.0;                     // Minimum Stop Loss Distance (Pips)
input double               InpMaxSLPips             = 50.0;                    // Maximum Allowed Stop Loss (Pips; skip huge sweeps)
input ENUM_ICT_TP_MODE     InpTPMode                = ICT_TP_OPPOSING_LIQUIDITY; // Take Profit Mode
input double               InpDefaultRR             = 2.5;                     // Fallback / Fixed Risk:Reward Multiple
input double               InpMinLiquidityRR        = 2.0;                     // Min R:R to Accept Opposing Liquidity Pool
input double               InpMaxLiquidityRR        = 4.0;                     // Max R:R to Accept Opposing Liquidity Pool

input group "=== Trade Management (Partial TP, BE, Trailing) ==="
input bool                 InpUsePartialTP          = true;                    // Close Partial Volume at Trigger R
input double               InpPartialTriggerR       = 1.5;                     // Partial TP Trigger (R)
input double               InpPartialClosePct       = 50.0;                    // Partial Volume Close (%)
input bool                 InpUseBreakEven          = true;                    // Move SL to Break-Even at Trigger R
input double               InpBETriggerR            = 1.5;                     // Break-Even Trigger Profit (R)
input double               InpBELockR               = 0.10;                    // Break-Even Locked Profit (R)
input bool                 InpUseATRTrail           = false;                   // Enable ATR Trailing Stop
input double               InpTrailStartR           = 2.0;                     // Trailing Activation Profit (R)
input double               InpTrailDistATR          = 1.5;                     // Trailing Distance (x ATR)
input double               InpTrailStepATR          = 0.25;                    // Min Trail Step (x ATR)

input group "=== Economic Calendar High-Impact News Filter ==="
input bool                 InpUseNewsFilter         = true;                    // Enable High-Impact News Blackout Filter
input int                  InpNewsMinsBefore        = 30;                      // Blackout Minutes BEFORE News Release
input int                  InpNewsMinsAfter         = 15;                      // Blackout Minutes AFTER News Release
input bool                 InpIncludeMediumNews     = false;                   // Also Block Medium-Impact (Orange) News
input bool                 InpCancelPendingOnNews   = true;                    // Cancel Unfilled Pending / Retest During News
input bool                 InpCloseOpenBeforeNews   = false;                   // Close Open Positions During News Blackout
input string               InpNewsCurrencies        = "";                      // Custom Currencies CSV (Empty = Auto From Symbol)

input group "=== Risk Controls & Safety Guards ==="
input int                  InpATRPeriod             = 14;                      // LTF ATR Period
input ENUM_ICT_LOT_MODE    InpLotMode               = ICT_LOT_RISK_PERCENT;    // Position Sizing Mode
input double               InpRiskPercent           = 0.75;                    // Risk Per Trade (% Equity)
input double               InpFixedLots             = 0.01;                    // Fixed Lot Size
input double               InpMaxLotSize            = 2.0;                     // Maximum Lot Size Cap
input double               InpMaxSpreadPips         = 2.2;                     // Max Spread (Pips, 0 = Off)
input double               InpMaxSpreadToSLPct      = 15.0;                    // Max Spread as % of SL Distance (0 = Off)
input int                  InpCooldownBars          = 6;                       // Min LTF Bars Between Entries on This Symbol
input int                  InpMaxTradesPerDay       = 2;                       // Max Entries Per Day on This Symbol
input int                  InpMaxConsecLossesDay    = 2;                       // Pause Symbol After N Consecutive Losses Today
input int                  InpMaxPortfolioPositions = 3;                       // Max Simultaneous Open Positions (This Magic)
input double               InpMaxDailyLossPct       = 2.5;                     // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong                InpMaxSlippagePoints     = 15;                      // Max Deviation / Slippage (Points)
input bool                 InpAllowLiveTrading      = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong                InpMagicNumber           = 620200;                  // EA Magic Number (Unique for ICT 2022)
input string               InpTradeComment          = "ICT_2022_Model";        // Order Comment
input bool                 InpDrawVisuals           = true;                    // Draw FVG/MSS/Sweep on Chart
input bool                 InpShowChartHUD          = true;                    // Display Status HUD on Chart

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade          g_trade;
SICT_TimeConfig g_tcfg;
CICT_NewsFilter g_news;

int             g_hATR       = INVALID_HANDLE;
int             g_hBiasFast  = INVALID_HANDLE;
int             g_hBiasSlow  = INVALID_HANDLE;
int             g_hBiasTrend = INVALID_HANDLE;

double          g_pipSize           = 0.0;
double          g_lastATR           = 0.0;
datetime        g_lastBarTime       = 0;
datetime        g_lastHudTime       = 0;
datetime        g_lastEntryBarTime  = 0;
datetime        g_lastSetupFVGTime  = 0;
datetime        g_pendingExpiryTime = 0;
bool            g_dailyHalted       = false;

SICT_Setup      g_activeRetest;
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

   if(!InpUsePDHL && !InpUsePWHL && !InpUseAsianHL && !InpUseLondonHL && !InpUseSwingLiquidity)
   {
      Print("[CONFIG ERROR] ICT 2022 Model requires at least one liquidity pool enabled.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpSwingLeft < 1 || InpSwingRight < 1 || InpDefaultRR <= 0.0)
   {
      Print("[CONFIG ERROR] Invalid ATR, swing, or R:R parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if((InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT) &&
      PeriodSeconds(InpBiasHTF) <= PeriodSeconds(_Period))
   {
      PrintFormat("[CONFIG ERROR] InpBiasHTF (%s) must be higher than chart timeframe (%s).",
                  EnumToString(InpBiasHTF), EnumToString(_Period));
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLotMode == ICT_LOT_RISK_PERCENT && (InpRiskPercent <= 0.0 || InpRiskPercent > 5.0))
   {
      Print("[CONFIG ERROR] InpRiskPercent must be in (0, 5.0].");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_tcfg.brokerBaseGMTOffset = InpBrokerBaseGMTOffset;
   g_tcfg.brokerDSTMode       = InpBrokerDSTMode;
   g_pipSize                  = ICT_GetPipSize(_Symbol);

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

   if(InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT)
   {
      g_hBiasFast  = iMA(_Symbol, InpBiasHTF, InpBiasFastEMA, 0, MODE_EMA, PRICE_CLOSE);
      g_hBiasSlow  = iMA(_Symbol, InpBiasHTF, InpBiasSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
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

   PrintFormat("[INIT OK] %s v1.10 | %s %s | Bias=%s(%s) | KZ=%d | PD=%d OTE=%d | News=%d(-%d/+%dm) | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period),
               EnumToString(InpBiasMode), EnumToString(InpBiasHTF),
               (int)InpUseKillzones, (int)InpRequirePremiumDisc, (int)InpRequireOTE,
               (int)InpUseNewsFilter, InpNewsMinsBefore, InpNewsMinsAfter, InpMagicNumber);

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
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

   // 1. High-Impact News Blackout Protection
   if(InpUseNewsFilter && (InpCancelPendingOnNews || InpCloseOpenBeforeNews))
   {
      string newsEv = "";
      if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
      {
         if(InpCancelPendingOnNews)
         {
            g_activeRetest.valid = false;
            if(ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
               ICT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "News: " + newsEv);
         }
         if(InpCloseOpenBeforeNews && ICT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0)
            ICT_CloseAllSymbolPositions(g_trade, _Symbol, InpMagicNumber, "News: " + newsEv);
      }
   }

   // 2. Manage open positions (Partial TP, Break-Even, ATR Trailing)
   ICT_ManageOpenPositions(g_trade, _Symbol, InpMagicNumber,
                           InpUsePartialTP, InpPartialTriggerR, InpPartialClosePct,
                           InpUseBreakEven, InpBETriggerR, InpBELockR,
                           InpUseATRTrail, g_lastATR, InpTrailStartR, InpTrailDistATR, InpTrailStepATR,
                           g_partialDoneTickets);

   // 2. Manage pending limit order invalidation, expiry, and optional KZ-end cancellation
   if(ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
   {
      if(InpCancelOutsideKZ && InpUseKillzones)
      {
         MqlDateTime nyCur;
         TimeToStruct(ICT_BrokerToNY(TimeCurrent(), g_tcfg), nyCur);
         if(GetActiveKillzone(nyCur) == 0)
            ICT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "Killzone ended");
      }
      // Recover expiry timestamp cleanly after terminal restart if needed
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
      ICT_ManagePendingOrderInvalidation(g_trade, _Symbol, InpMagicNumber,
                                         InpInvalidatePreFillRR, g_pendingExpiryTime);
   }

   // 3. Closed-bar evaluation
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

//+------------------------------------------------------------------+
//| Helper: Active Killzone ID (NY Time)                             |
//+------------------------------------------------------------------+
int GetActiveKillzone(const MqlDateTime &ny)
{
   return(ICT_GetKillzoneId(ny,
                            InpTradeLondonKZ, InpLondonStartHourNY * 60, InpLondonEndHourNY * 60,
                            InpTradeNYAMKZ,   InpNYAMStartHourNY * 60,   InpNYAMEndHourNY * 60,
                            InpTradeNYPMKZ,   13 * 60 + 30,              16 * 60));
}

//+------------------------------------------------------------------+
//| Step 1: Evaluate HTF / Midnight Open Directional Bias            |
//| Returns: +1 Bull, -1 Bear, 0 Both Allowed (if BIAS_NONE)         |
//|          99 = Conflict / Flat (Skip Trade)                       |
//+------------------------------------------------------------------+
int EvaluateBias2022(const datetime refBrokerTime)
{
   if(InpBiasMode == ICT_BIAS_NONE)
      return(0);

   int htfBias = 0;
   if(InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT)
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

   int midBias = 0;
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT)
   {
      double midOpen = ICT_GetNYMidnightOpen(_Symbol, _Period, refBrokerTime, g_tcfg);
      double cl1     = iClose(_Symbol, _Period, 1);
      if(midOpen <= 0.0 || cl1 <= 0.0) return(99);
      midBias = (cl1 < midOpen) ? 1 : ((cl1 > midOpen) ? -1 : 99);
   }

   if(InpBiasMode == ICT_BIAS_HTF_EMA)       return(htfBias);
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN) return(midBias);
   return((htfBias == midBias && htfBias != 0) ? htfBias : 99);
}

//+------------------------------------------------------------------+
//| Executed Once Per Newly Closed Bar                               |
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
   TimeToStruct(ICT_BrokerToNY(closedBarTime, g_tcfg), nyBar1);

   // Process active retest setup first if in Retest-Close mode
   if(g_activeRetest.valid)
      ProcessRetestConfirmation(g_lastATR);

   // 1. Killzone & Friday cutoff check
   int kzId = GetActiveKillzone(nyBar1);
   if(InpUseKillzones && kzId == 0)
      return;
   if(InpAvoidFridayLate && nyBar1.day_of_week == 5 && nyBar1.hour >= InpFridayCutoffHourNY)
      return;

   // 2. Single position / pending order per symbol + portfolio cap
   if(ICT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0 ||
      ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
      return;

   if(InpMaxPortfolioPositions > 0 && ICT_CountPortfolioPositions(InpMagicNumber) >= InpMaxPortfolioPositions)
      return;

   // 3. Cooldown between entries
   if(InpCooldownBars > 0 && g_lastEntryBarTime > 0)
   {
      int barsSince = Bars(_Symbol, _Period, g_lastEntryBarTime, g_lastBarTime) - 1;
      if(barsSince < InpCooldownBars)
         return;
   }

   // 4. Restart-safe daily trade count, consecutive losses, and daily loss circuit breaker
   int tradesToday = 0, consecLosses = 0;
   ICT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);
   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay)
      return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay)
      return;

   double dailyPnLPct = 0.0;
   if(ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct))
   {
      g_dailyHalted = true;
      PrintFormat("[CIRCUIT BREAKER] Daily P&L %.2f%% <= -%.2f%%. Halting entries.", dailyPnLPct, InpMaxDailyLossPct);
      return;
   }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   string activeNews = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), activeNews))
   {
      PrintFormat("[ICT22 NEWS BLOCK] Skipping new setup during %s.", activeNews);
      return;
   }

   // 5. Evaluate HTF / Midnight bias
   int bias = EvaluateBias2022(closedBarTime);
   if(bias == 99)
      return;

   // 6. Collect all enabled liquidity pools
   SICT_LiquidityPool pools[];
   int poolCount = ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                                             InpUsePDHL, InpUsePWHL, InpUseAsianHL, InpUseLondonHL,
                                             InpUseSwingLiquidity, InpSwingLookbackBars,
                                             InpSwingLeft, InpSwingRight, pools);
   if(poolCount == 0)
      return;

   // 7. Full ICT 2022 Sequence Check: Liquidity Sweep -> Displacement + MSS -> FVG -> Discount/Premium/OTE
   SICT_Setup setup;
   ZeroMemory(setup);
   setup.valid = false;

   int dirs[2] = {1, -1};
   for(int d = 0; d < 2 && !setup.valid; d++)
   {
      int dir = dirs[d];
      if(bias != 0 && bias != dir)
         continue;

      // Step 2: Mandatory Liquidity Sweep in this direction
      SICT_SweepEvent sweep;
      if(!ICT_DetectLiquiditySweep(_Symbol, _Period, pools, InpSweepLookbackBars,
                                   InpMinSweepPips * g_pipSize, InpSweepRequireReclaim, dir, sweep))
         continue;

      // Step 3: Check displaced FVG on bar [1] or [2] (handles MSS completing on bar [1] right after FVG)
      for(int fvgBar = 1; fvgBar <= 2; fvgBar++)
      {
         // FVG impulse must form AFTER (or starting from) the liquidity sweep bar
         if(sweep.sweepBarIndex < fvgBar + 1)
            continue;

         SICT_FVG fvg;
         if(!ICT_DetectFVGAtBar(_Symbol, _Period, fvgBar, dir, g_lastATR, g_pipSize,
                                InpMinFVGATR, InpMinFVGPips, InpMinDispBodyATR, InpMinDispBodyRatio, fvg))
            continue;

         if(fvg.thirdBarTime == g_lastSetupFVGTime)
            continue;

         // Mandatory Market Structure Shift (MSS) broken by displacement close
         double mssLevel = 0.0;
         if(!ICT_ConfirmMSS(_Symbol, _Period, dir, fvgBar, InpMSSMaxLookbackBars,
                            InpSwingLeft, InpSwingRight, mssLevel))
            continue;

         // Measure exact Dealing Range: sweep extreme -> highest/lowest point of post-MSS impulse [1..fvgBar+1]
         double legExtreme = (dir > 0) ? iHigh(_Symbol, _Period, 1) : iLow(_Symbol, _Period, 1);
         for(int k = 1; k <= fvgBar + 1; k++)
         {
            if(dir > 0 && iHigh(_Symbol, _Period, k) > legExtreme) legExtreme = iHigh(_Symbol, _Period, k);
            if(dir < 0 && iLow(_Symbol,  _Period, k) < legExtreme) legExtreme = iLow(_Symbol,  _Period, k);
         }

         double rangeLow  = (dir > 0) ? sweep.sweepExtreme : legExtreme;
         double rangeHigh = (dir > 0) ? legExtreme         : sweep.sweepExtreme;

         // Step 3b: Premium/Discount and optional OTE (0.618 - 0.786 Fib) confluence check
         double plannedEntry = GetFVGEntryPrice2022(fvg);
         if(!ICT_CheckDealingRange(dir, plannedEntry, rangeLow, rangeHigh, InpRequirePremiumDisc, InpRequireOTE))
            continue;

         // Full 4-step ICT 2022 setup confirmed!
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

   if(!setup.valid)
      return;

   g_lastSetupFVGTime = setup.fvg.thirdBarTime;
   datetime expiryTime = (InpPendingExpiryBars > 0)
                         ? (TimeCurrent() + (datetime)(InpPendingExpiryBars * PeriodSeconds(_Period)))
                         : 0;

   ICT_DrawSetupVisuals("ICT22", setup, (expiryTime > 0 ? expiryTime : TimeCurrent() + 3600), InpDrawVisuals);

   if(InpEntryStyle == ICT_ENTRY_RETEST_CLOSE)
   {
      g_activeRetest      = setup;
      g_retestBarsWaited  = 0;
      g_pendingExpiryTime = expiryTime;
      PrintFormat("[ICT22 ARMED] %s %s | KZ=%s | Sweep=%s(%.5f) | MSS=%.5f | FVG=[%.5f..%.5f]",
                  (setup.direction > 0 ? "BUY" : "SELL"), _Symbol, ICT_KillzoneName(kzId),
                  setup.sweepLabel, setup.sweepLevel, setup.mssLevel,
                  setup.fvg.zoneLow, setup.fvg.zoneHigh);
      return;
   }

   Submit2022Order(setup, pools, g_lastATR, expiryTime, false);
}

//+------------------------------------------------------------------+
//| Process Confirmed Retest-Close Entry                             |
//+------------------------------------------------------------------+
void ProcessRetestConfirmation(const double atrVal)
{
   g_retestBarsWaited++;
   if(g_retestBarsWaited > InpPendingExpiryBars ||
      (g_pendingExpiryTime > 0 && TimeCurrent() >= g_pendingExpiryTime))
   {
      g_activeRetest.valid = false;
      return;
   }

   if(ICT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0)
   {
      g_activeRetest.valid = false;
      return;
   }

   double o1 = iOpen(_Symbol, _Period, 1);
   double h1 = iHigh(_Symbol, _Period, 1);
   double l1 = iLow(_Symbol,  _Period, 1);
   double c1 = iClose(_Symbol, _Period, 1);
   int dir   = g_activeRetest.direction;

   // Invalidate if candle closed completely past the FVG or past sweep extreme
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

   if(!retested)
      return;

   string newsEv = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
   {
      PrintFormat("[ICT22 NEWS BLOCK] Retest skipped during %s.", newsEv);
      if(InpCancelPendingOnNews) g_activeRetest.valid = false;
      return;
   }

   SICT_LiquidityPool pools[];
   ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, InpUsePWHL, InpUseAsianHL, InpUseLondonHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools);

   Submit2022Order(g_activeRetest, pools, atrVal, 0, true);
   g_activeRetest.valid = false;
}

//+------------------------------------------------------------------+
//| Compute FVG Entry Price                                          |
//+------------------------------------------------------------------+
double GetFVGEntryPrice2022(const SICT_FVG &fvg)
{
   if(InpFVGEntryPrice == ICT_FVG_CE_50)
      return(fvg.cePrice);

   if(InpFVGEntryPrice == ICT_FVG_EDGE_25)
   {
      double span = fvg.zoneHigh - fvg.zoneLow;
      return((fvg.direction > 0) ? (fvg.zoneHigh - span * 0.25) : (fvg.zoneLow + span * 0.25));
   }

   return((fvg.direction > 0) ? fvg.zoneHigh : fvg.zoneLow);
}

//+------------------------------------------------------------------+
//| Step 4: Submit Limit or Market Order with Structural SL & TP     |
//+------------------------------------------------------------------+
void Submit2022Order(const SICT_Setup &setup, const SICT_LiquidityPool &pools[],
                     const double atrVal, const datetime expiryTime, const bool forceMarket)
{
   int    digits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop = ICT_GetMinStopDistance(_Symbol);
   if(ask <= 0.0 || bid <= 0.0) return;

   int dir = setup.direction;
   double desiredEntry = NormalizeDouble(GetFVGEntryPrice2022(setup.fvg), digits);

   bool useMarket = forceMarket;
   double entryPrice = desiredEntry;

   if(!useMarket)
   {
      if(dir > 0)
      {
         if(desiredEntry <= ask - minStop)
         {
            entryPrice = desiredEntry;
         }
         else if(ask > setup.fvg.zoneLow && ask <= setup.fvg.zoneHigh + atrVal * 0.15)
         {
            useMarket  = true;
            entryPrice = ask;
         }
         else
         {
            return;
         }
      }
      else
      {
         if(desiredEntry >= bid + minStop)
         {
            entryPrice = desiredEntry;
         }
         else if(bid < setup.fvg.zoneHigh && bid >= setup.fvg.zoneLow - atrVal * 0.15)
         {
            useMarket  = true;
            entryPrice = bid;
         }
         else
         {
            return;
         }
      }
   }
   else
   {
      entryPrice = (dir > 0) ? ask : bid;
   }

   // 1. Structural Stop Loss
   double slBuf   = atrVal * InpSLBufferATR;
   double slPrice = 0.0;

   if(InpSLMode == ICT_SL_SWEEP_EXTREME)
      slPrice = (dir > 0) ? (setup.sweepExtreme - slBuf) : (setup.sweepExtreme + slBuf);
   else if(InpSLMode == ICT_SL_FVG_CANDLE1)
      slPrice = (dir > 0) ? (setup.fvg.candle1Low - slBuf) : (setup.fvg.candle1High + slBuf);
   else
      slPrice = (dir > 0) ? (entryPrice - atrVal * InpSLATRMultiple) : (entryPrice + atrVal * InpSLATRMultiple);

   double slDist = (dir > 0) ? (entryPrice - slPrice) : (slPrice - entryPrice);
   if(slDist <= 0.0) return;

   double minSLDist = MathMax(InpMinSLPips * g_pipSize, minStop);
   double maxSLDist = InpMaxSLPips * g_pipSize;

   if(slDist < minSLDist) slDist = minSLDist;
   if(maxSLDist > 0.0 && slDist > maxSLDist)
   {
      PrintFormat("[ICT22 SKIP] Structural SL %.1f pips exceeds InpMaxSLPips %.1f.", slDist / g_pipSize, InpMaxSLPips);
      return;
   }

   slPrice = NormalizeDouble((dir > 0) ? (entryPrice - slDist) : (entryPrice + slDist), digits);

   // 2. Spread & Spread-to-SL Ratio Guard
   double spreadPips = ICT_GetCurrentSpreadPips(_Symbol, g_pipSize);
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
      return;

   double slPips = slDist / g_pipSize;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0 && ((spreadPips / slPips) * 100.0) > InpMaxSpreadToSLPct)
      return;

   // 3. Take Profit: Opposing Liquidity Pool (clamped to [MinRR, MaxRR]) or Default R:R
   double tpDist = slDist * InpDefaultRR;
   string tpTag  = "RR";
   if(InpTPMode == ICT_TP_OPPOSING_LIQUIDITY)
   {
      double liqTarget = ICT_FindOpposingLiquidityTarget(dir, entryPrice, slDist,
                                                         InpMinLiquidityRR, InpMaxLiquidityRR, pools);
      if(liqTarget > 0.0)
      {
         tpDist = MathAbs(liqTarget - entryPrice);
         tpTag  = "LIQ";
      }
   }
   if(tpDist < minStop) tpDist = minStop;
   double tpPrice = NormalizeDouble((dir > 0) ? (entryPrice + tpDist) : (entryPrice - tpDist), digits);

   // 4. Lot Sizing & Margin Check
   double lots = ICT_CalculateLotSize(_Symbol, InpLotMode, InpRiskPercent, InpFixedLots, InpMaxLotSize, slDist);
   if(lots <= 0.0) return;

   ENUM_ORDER_TYPE marginOrderType = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!ICT_CheckFreeMargin(marginOrderType, _Symbol, lots, entryPrice, 0.85))
      return;

   // 5. Submit Order (GTC on broker side; exact expiry managed in OnTick for universal broker support)
   bool ok = false;
   if(useMarket)
   {
      ok = (dir > 0)
           ? g_trade.Buy(lots, _Symbol, ask, slPrice, tpPrice, InpTradeComment)
           : g_trade.Sell(lots, _Symbol, bid, slPrice, tpPrice, InpTradeComment);
   }
   else
   {
      ok = (dir > 0)
           ? g_trade.BuyLimit(lots, entryPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, InpTradeComment)
           : g_trade.SellLimit(lots, entryPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, InpTradeComment);
      if(ok) g_pendingExpiryTime = expiryTime;
   }

   if(ok)
   {
      g_lastEntryBarTime = g_lastBarTime;
      PrintFormat("[ICT22 %s OK] %s %.2f %s @ %.5f | SL=%.5f (%.1fp) | TP=%.5f (%s %.2fR) | Sweep=%s | MSS=%.5f | Ret=%u",
                  (useMarket ? "MKT" : "LIMIT"), (dir > 0 ? "BUY" : "SELL"), lots, _Symbol,
                  entryPrice, slPrice, slPips, tpPrice, tpTag, tpDist / slDist,
                  setup.sweepLabel, setup.mssLevel, g_trade.ResultRetcode());
   }
   else
   {
      PrintFormat("[ICT22 ORDER ERR] %s %.2f %s @ %.5f | Ret=%u (%s)",
                  (dir > 0 ? "BUY" : "SELL"), lots, _Symbol, entryPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Compact On-Chart HUD                                             |
//+------------------------------------------------------------------+
void UpdateChartHUD()
{
   MqlDateTime ny;
   TimeToStruct(ICT_BrokerToNY(TimeCurrent(), g_tcfg), ny);
   int kzId = GetActiveKillzone(ny);
   int bias = EvaluateBias2022(TimeCurrent());
   string biasStr = (bias == 1) ? "BULL" : ((bias == -1) ? "BEAR" : ((bias == 0) ? "BOTH" : "CONFLICT"));

   int tradesToday = 0, consecLosses = 0;
   ICT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct);

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.10 [%s] | %s %s\n"
      "NY Time: %02d:%02d (%s) | KZ: %s | Bias: %s\n"
      "News: %s\n"
      "ATR: %.1f pips | Spread: %.1f pips | Pending: %d | Open: %d\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period),
      ny.hour, ny.min, (ICT_IsNewYorkDST_UTC(ICT_BrokerToUTC(TimeCurrent(), g_tcfg)) ? "EDT" : "EST"),
      ICT_KillzoneName(kzId), biasStr,
      g_news.GetHUDStatus(TimeCurrent()),
      (g_pipSize > 0.0 ? g_lastATR / g_pipSize : 0.0),
      ICT_GetCurrentSpreadPips(_Symbol, g_pipSize),
      ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber),
      ICT_CountSymbolPositions(_Symbol, InpMagicNumber),
      tradesToday, InpMaxTradesPerDay, consecLosses, InpMaxConsecLossesDay,
      dailyPnLPct, (g_dailyHalted ? "[HALTED]" : "[ACTIVE]")
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
