//+------------------------------------------------------------------+
//|                                         ICT_Forex_SilverBullet_EA.mq5  |
//|            ICT Silver Bullet Automated Trading Model (MT5)       |
//|      London (03-04 NY) | NY AM (10-11 NY) | NY PM (14-15 NY)     |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.10"
#property description "Strict non-repainting ICT Silver Bullet EA with exact NY DST conversion,"
#property description "liquidity sweep & MSS validation, displaced FVG limit/retest execution,"
#property description "opposing liquidity or R:R targeting, high-impact news filter, and risk guards."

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

input group "=== Silver Bullet 1-Hour NY Windows ==="
input bool                 InpTradeLondonSB         = true;                    // Enable London Open SB (03:00 - 04:00 NY)
input bool                 InpTradeNYAMSB           = true;                    // Enable NY AM SB (10:00 - 11:00 NY)
input bool                 InpTradeNYPMSB           = false;                   // Enable NY PM SB (14:00 - 15:00 NY)
input int                  InpWindowGraceMinutes    = 30;                      // Minutes After Window End Before Canceling Unfilled Limit
input bool                 InpCancelPendingAfterWin = true;                    // Cancel Unfilled Pending Orders After Window + Grace
input int                  InpMaxTradesPerWindow    = 1;                       // Max Filled Trades Per Silver Bullet Window
input bool                 InpAvoidFridayNYPM       = true;                    // Skip Friday NY PM Silver Bullet Window

input group "=== Silver Bullet Liquidity, MSS & FVG Rules ==="
input bool                 InpRequireLiquiditySweep = true;                    // Require Pre/In-Window Liquidity Sweep Before FVG
input int                  InpSweepLookbackBars     = 18;                      // Liquidity Sweep Lookback (Closed LTF Bars)
input double               InpMinSweepPips          = 0.5;                     // Minimum Wick Beyond Liquidity Pool (Pips)
input bool                 InpSweepRequireReclaim   = false;                   // Require Sweep Candle/Latest Bar to Reclaim Level
input bool                 InpUsePDHL               = true;                    // Track Previous Day High / Low (PDH/PDL)
input bool                 InpUseAsianHL            = true;                    // Track Asian Session High / Low (20:00-00:00 NY)
input bool                 InpUseLondonHL           = true;                    // Track London Session High / Low (02:00-05:00 NY)
input bool                 InpUseSwingLiquidity     = true;                    // Track Recent Confirmed Swing Highs / Lows
input int                  InpSwingLookbackBars     = 48;                      // Swing Liquidity Lookback (Bars)
input int                  InpSwingLeft             = 2;                       // Fractal Swing Left Bars
input int                  InpSwingRight            = 2;                       // Fractal Swing Right Bars
input bool                 InpRequireMSS            = true;                    // Require Market Structure Shift (MSS) on Break Leg
input int                  InpMSSMaxLookbackBars    = 24;                      // Max Bars Back to Locate Opposing MSS Swing
input double               InpMinDispBodyATR        = 0.80;                    // Displacement Middle Candle Min Body (x ATR)
input double               InpMinDispBodyRatio      = 0.50;                    // Displacement Candle Min Body / Range Ratio (0-1)
input double               InpMinFVGATR             = 0.25;                    // Minimum FVG Size (x ATR)
input double               InpMinFVGPips            = 1.5;                     // Minimum FVG Size (Pips)
input bool                 InpRequirePremiumDisc    = false;                   // Require Discount (Buy) / Premium (Sell) Entry

input group "=== Optional HTF Directional Bias ==="
input ENUM_ICT_BIAS_MODE   InpBiasMode              = ICT_BIAS_NONE;           // Directional Bias Filter
input ENUM_TIMEFRAMES      InpBiasHTF               = PERIOD_H1;               // HTF Bias Timeframe (if HTF EMA enabled)
input int                  InpBiasFastEMA           = 20;                      // HTF Bias Fast EMA
input int                  InpBiasSlowEMA           = 50;                      // HTF Bias Slow EMA

input group "=== Entry Execution, SL & TP ==="
input ENUM_ICT_ENTRY_STYLE InpEntryStyle            = ICT_ENTRY_LIMIT_ORDER;   // Entry Style (Limit into FVG vs Retest Close)
input ENUM_ICT_FVG_PRICE   InpFVGEntryPrice         = ICT_FVG_EDGE;            // FVG Entry Level (Near Edge / 25% / 50% CE)
input int                  InpRetestExpiryBars      = 10;                      // Retest Mode: Max Bars to Wait for FVG Retest
input double               InpInvalidatePreFillRR   = 1.5;                     // Cancel Unfilled Limit if Price Runs X R Before Fill (0=Off)
input ENUM_ICT_SL_MODE     InpSLMode                = ICT_SL_FVG_CANDLE1;      // Stop Loss Structural Placement
input double               InpSLBufferATR           = 0.25;                    // Extra Buffer Beyond Structural SL (x ATR)
input double               InpSLATRMultiple         = 2.0;                     // SL ATR Multiple (only for SL_ATR_MULTIPLE)
input double               InpMinSLPips             = 6.0;                     // Minimum Stop Loss Distance (Pips)
input double               InpMaxSLPips             = 35.0;                    // Maximum Allowed Stop Loss (Pips; skip oversized setups)
input ENUM_ICT_TP_MODE     InpTPMode                = ICT_TP_FIXED_RR;         // Take Profit Mode
input double               InpDefaultRR             = 2.2;                     // Default Risk:Reward Multiple
input double               InpMinTargetPips         = 10.0;                    // Silver Bullet Min Draw-on-Liquidity (Pips; ICT 10-15p rule)
input double               InpMinLiquidityRR        = 1.8;                     // Min R:R When Targeting Opposing Liquidity
input double               InpMaxLiquidityRR        = 3.5;                     // Max R:R When Targeting Opposing Liquidity

input group "=== Trade Management (Partial TP, BE, Trailing) ==="
input bool                 InpUsePartialTP          = false;                   // Close Partial Volume at Trigger R
input double               InpPartialTriggerR       = 1.2;                     // Partial TP Trigger (R)
input double               InpPartialClosePct       = 50.0;                    // Partial Volume Close (%)
input bool                 InpUseBreakEven          = true;                    // Move SL to Break-Even at Trigger R
input double               InpBETriggerR            = 1.2;                     // Break-Even Trigger Profit (R)
input double               InpBELockR               = 0.10;                    // Break-Even Locked Profit (R)
input bool                 InpUseATRTrail           = false;                   // Enable ATR Trailing Stop
input double               InpTrailStartR           = 1.8;                     // Trailing Activation Profit (R)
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
input double               InpMaxSpreadPips         = 2.0;                     // Max Spread (Pips, 0 = Off)
input double               InpMaxSpreadToSLPct      = 15.0;                    // Max Spread as % of SL Distance (0 = Off)
input int                  InpMaxTradesPerDay       = 2;                       // Max Trades Per Day on This Symbol
input int                  InpMaxConsecLossesDay    = 2;                       // Pause Symbol After N Consecutive Losses Today
input int                  InpMaxPortfolioPositions = 3;                       // Max Simultaneous Open Positions (This Magic)
input double               InpMaxDailyLossPct       = 2.5;                     // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong                InpMaxSlippagePoints     = 15;                      // Max Deviation / Slippage (Points)
input bool                 InpAllowLiveTrading      = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong                InpMagicNumber           = 610200;                  // EA Magic Number (Unique for Silver Bullet)
input string               InpTradeComment          = "ICT_SilverBullet";      // Order Comment
input bool                 InpDrawVisuals           = true;                    // Draw FVG/MSS/Sweep on Chart
input bool                 InpShowChartHUD          = true;                    // Display Status HUD on Chart

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade          g_trade;
SICT_TimeConfig g_tcfg;
CICT_NewsFilter g_news;

int             g_hATR      = INVALID_HANDLE;
int             g_hBiasFast = INVALID_HANDLE;
int             g_hBiasSlow = INVALID_HANDLE;

double          g_pipSize         = 0.0;
double          g_lastATR         = 0.0;
datetime        g_lastBarTime     = 0;
datetime        g_lastHudTime     = 0;
datetime        g_lastSetupFVGTime = 0;
datetime        g_pendingExpiryTime = 0;
bool            g_dailyHalted     = false;

// Active retest-mode setup tracking
SICT_Setup      g_activeRetest;
int             g_retestBarsWaited = 0;
int             g_retestWindowKey  = 0;

// Partial TP guard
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

   if(!InpTradeLondonSB && !InpTradeNYAMSB && !InpTradeNYPMSB)
   {
      Print("[CONFIG ERROR] Enable at least one Silver Bullet window.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(PeriodSeconds(_Period) > PeriodSeconds(PERIOD_M15))
   {
      Print("[CONFIG ERROR] Silver Bullet requires M1, M5, or M15 chart timeframe (1-hour windows).");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpSwingLeft < 1 || InpSwingRight < 1 || InpDefaultRR <= 0.0)
   {
      Print("[CONFIG ERROR] Invalid ATR, swing, or R:R parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if((InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT) &&
      (PeriodSeconds(InpBiasHTF) <= PeriodSeconds(_Period) || InpBiasFastEMA <= 0 || InpBiasSlowEMA <= InpBiasFastEMA))
   {
      Print("[CONFIG ERROR] Invalid HTF bias timeframe or EMA periods.");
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
      g_hBiasFast = iMA(_Symbol, InpBiasHTF, InpBiasFastEMA, 0, MODE_EMA, PRICE_CLOSE);
      g_hBiasSlow = iMA(_Symbol, InpBiasHTF, InpBiasSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
      if(g_hBiasFast == INVALID_HANDLE || g_hBiasSlow == INVALID_HANDLE)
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

   PrintFormat("[INIT OK] %s v1.10 | %s %s | Windows(Lon=%d NYAM=%d NYPM=%d) | Sweep=%d MSS=%d | News=%d(-%d/+%dm) | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period),
               (int)InpTradeLondonSB, (int)InpTradeNYAMSB, (int)InpTradeNYPMSB,
               (int)InpRequireLiquiditySweep, (int)InpRequireMSS,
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
   if(g_hATR      != INVALID_HANDLE) { IndicatorRelease(g_hATR);      g_hATR      = INVALID_HANDLE; }
   if(g_hBiasFast != INVALID_HANDLE) { IndicatorRelease(g_hBiasFast); g_hBiasFast = INVALID_HANDLE; }
   if(g_hBiasSlow != INVALID_HANDLE) { IndicatorRelease(g_hBiasSlow); g_hBiasSlow = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   if(Bars(_Symbol, _Period) < MathMax(InpSwingLookbackBars, 60))
      return;

   // 1. High-Impact News Blackout Protection (cancel pending / optional close open)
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

   // 2. Manage pending limit order invalidation & expiry (also enforce post-window cleanup after restart)
   if(ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
   {
      if(InpCancelPendingAfterWin && g_pendingExpiryTime == 0)
      {
         MqlDateTime nyCur;
         TimeToStruct(ICT_BrokerToNY(TimeCurrent(), g_tcfg), nyCur);
         if(ICT_GetSilverBulletWindow(nyCur, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB) == 0)
            ICT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "Outside SB window after restart");
      }
      ICT_ManagePendingOrderInvalidation(g_trade, _Symbol, InpMagicNumber,
                                         InpInvalidatePreFillRR, g_pendingExpiryTime);
   }

   // 3. New closed-bar evaluation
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
//| Count filled deals in the specific Silver Bullet hour            |
//+------------------------------------------------------------------+
int CountFilledTradesInWindow(const datetime windowStartBroker, const datetime windowEndBroker)
{
   int count = 0;
   if(!HistorySelect(windowStartBroker, windowEndBroker + 3600))
      return(0);

   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN)
         count++;
   }
   return(count);
}

//+------------------------------------------------------------------+
//| Optional Directional Bias (+1 Bull, -1 Bear, 0 Both, 99 Conflict)|
//+------------------------------------------------------------------+
int EvaluateBias(const datetime refBrokerTime)
{
   if(InpBiasMode == ICT_BIAS_NONE)
      return(0);

   int htfBias = 0;
   if(InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT)
   {
      if(Bars(_Symbol, InpBiasHTF) < InpBiasSlowEMA + 5)
         return(99);
      double f[], s[];
      ArraySetAsSeries(f, true);
      ArraySetAsSeries(s, true);
      if(CopyBuffer(g_hBiasFast, 0, 0, 3, f) < 3 || CopyBuffer(g_hBiasSlow, 0, 0, 3, s) < 3)
         return(99);
      if(f[1] > s[1])      htfBias = 1;
      else if(f[1] < s[1]) htfBias = -1;
      else                 return(99);
   }

   int midBias = 0;
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT)
   {
      double midOpen = ICT_GetNYMidnightOpen(_Symbol, _Period, refBrokerTime, g_tcfg);
      double cl1     = iClose(_Symbol, _Period, 1);
      if(midOpen <= 0.0 || cl1 <= 0.0) return(99);
      // ICT Power-of-3: Buy below NY Midnight Open (discount), Sell above NY Midnight Open (premium)
      midBias = (cl1 < midOpen) ? 1 : ((cl1 > midOpen) ? -1 : 99);
   }

   if(InpBiasMode == ICT_BIAS_HTF_EMA)       return(htfBias);
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN) return(midBias);
   return((htfBias == midBias && htfBias != 0) ? htfBias : 99);
}

//+------------------------------------------------------------------+
//| Executed once per closed bar                                     |
//+------------------------------------------------------------------+
void OnNewBar()
{
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, 3, atrBuf) < 3 || atrBuf[1] <= 0.0)
      return;
   g_lastATR = atrBuf[1];

   datetime closedBarTime = iTime(_Symbol, _Period, 1);
   MqlDateTime nyNow, nyBar1;
   TimeToStruct(ICT_BrokerToNY(TimeCurrent(), g_tcfg), nyNow);
   TimeToStruct(ICT_BrokerToNY(closedBarTime, g_tcfg), nyBar1);

   int winIdNow  = ICT_GetSilverBulletWindow(nyNow,  InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);
   int winIdBar1 = ICT_GetSilverBulletWindow(nyBar1, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);

   // Check active retest-close pending setup first (if EntryStyle == ICT_ENTRY_RETEST_CLOSE)
   if(g_activeRetest.valid)
   {
      ProcessRetestConfirmation(g_lastATR, nyNow);
   }

   // Only search for NEW Silver Bullet FVG setups when the newly closed bar [1] is inside an enabled SB window
   if(winIdBar1 == 0)
      return;

   if(InpAvoidFridayNYPM && nyBar1.day_of_week == 5 && winIdBar1 == 3)
      return;

   // Already holding a position or working a pending limit order on this symbol
   if(ICT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0 ||
      ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
      return;

   if(InpMaxPortfolioPositions > 0 && ICT_CountPortfolioPositions(InpMagicNumber) >= InpMaxPortfolioPositions)
      return;

   // Enforce max trades per Silver Bullet window (restart-safe)
   int windowKey = ICT_NYDayKey(nyBar1) * 10 + winIdBar1;
   datetime approxWinStart = closedBarTime - (datetime)(nyBar1.min * 60 + nyBar1.sec);
   datetime approxWinEnd   = approxWinStart + 3600 + (datetime)(InpWindowGraceMinutes * 60);

   int filledThisWin = CountFilledTradesInWindow(approxWinStart, approxWinEnd);
   if(filledThisWin >= InpMaxTradesPerWindow)
      return;

   // Daily trade & consecutive loss limits
   int tradesToday = 0, consecLosses = 0;
   ICT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);
   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay)
      return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay)
      return;

   // Account daily loss circuit breaker
   double dailyPnLPct = 0.0;
   if(ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct))
   {
      g_dailyHalted = true;
      PrintFormat("[CIRCUIT BREAKER] Daily P&L %.2f%% <= -%.2f%%. Halting entries.", dailyPnLPct, InpMaxDailyLossPct);
      return;
   }
   g_dailyHalted = false;

   // Verify trading permissions & High-Impact News Blackout
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   string activeNews = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), activeNews))
   {
      PrintFormat("[SB NEWS BLOCK] Skipping new setup during %s.", activeNews);
      return;
   }

   // Collect liquidity pools for sweep detection and opposing draw-on-liquidity TP
   SICT_LiquidityPool pools[];
   ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, false, InpUseAsianHL, InpUseLondonHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools);

   int biasFilter = EvaluateBias(closedBarTime);
   if(biasFilter == 99)
      return;

   // Scan bar [1] for a freshly completed displaced FVG (bars [3], [2], [1])
   SICT_Setup setup;
   ZeroMemory(setup);
   setup.valid = false;

   int dirs[2] = {1, -1};
   for(int d = 0; d < 2; d++)
   {
      int dir = dirs[d];
      if(biasFilter != 0 && biasFilter != dir)
         continue;

      // 1. Freshly completed displaced FVG at bar [1]
      SICT_FVG fvg;
      if(!ICT_DetectFVGAtBar(_Symbol, _Period, 1, dir, g_lastATR, g_pipSize,
                             InpMinFVGATR, InpMinFVGPips, InpMinDispBodyATR, InpMinDispBodyRatio, fvg))
         continue;

      if(fvg.thirdBarTime == g_lastSetupFVGTime)
         continue;

      // 2. Optional Liquidity Sweep prior to / during window
      SICT_SweepEvent sweep;
      ZeroMemory(sweep);
      sweep.valid = false;
      if(InpRequireLiquiditySweep)
      {
         if(!ICT_DetectLiquiditySweep(_Symbol, _Period, pools, InpSweepLookbackBars,
                                      InpMinSweepPips * g_pipSize, InpSweepRequireReclaim, dir, sweep))
            continue;
         // Sweep must occur at or before the FVG impulse candle [2]
         if(sweep.sweepBarIndex < 2)
            continue;
      }

      // 3. Optional Market Structure Shift (MSS) confirmation
      double mssLevel = 0.0;
      if(InpRequireMSS)
      {
         if(!ICT_ConfirmMSS(_Symbol, _Period, dir, 1, InpMSSMaxLookbackBars,
                            InpSwingLeft, InpSwingRight, mssLevel))
            continue;
      }

      // 4. Compute Dealing Range (sweep extreme / FVG leg origin -> current bar extreme)
      double rangeLow  = (dir > 0) ? (sweep.valid ? MathMin(sweep.sweepExtreme, fvg.candle1Low) : fvg.candle1Low)
                                   : iLow(_Symbol, _Period, 1);
      double rangeHigh = (dir > 0) ? iHigh(_Symbol, _Period, 1)
                                   : (sweep.valid ? MathMax(sweep.sweepExtreme, fvg.candle1High) : fvg.candle1High);

      double plannedEntry = GetFVGEntryPrice(fvg);
      if(!ICT_CheckDealingRange(dir, plannedEntry, rangeLow, rangeHigh, InpRequirePremiumDisc, false))
         continue;

      // Valid Silver Bullet setup confirmed!
      setup.valid        = true;
      setup.direction    = dir;
      setup.setupTime    = closedBarTime;
      setup.mssLevel     = mssLevel;
      setup.sweepLevel   = sweep.valid ? sweep.sweptLevel : 0.0;
      setup.sweepExtreme = sweep.valid ? sweep.sweepExtreme : (dir > 0 ? fvg.candle1Low : fvg.candle1High);
      setup.sweepLabel   = sweep.valid ? sweep.poolLabel : "NONE";
      setup.rangeLow     = rangeLow;
      setup.rangeHigh    = rangeHigh;
      setup.fvg          = fvg;
      break;
   }

   if(!setup.valid)
      return;

   g_lastSetupFVGTime = setup.fvg.thirdBarTime;

   // Draw chart visuals if enabled
   ICT_DrawSetupVisuals("SB", setup, approxWinEnd, InpDrawVisuals);

   if(InpEntryStyle == ICT_ENTRY_RETEST_CLOSE)
   {
      g_activeRetest      = setup;
      g_retestBarsWaited  = 0;
      g_retestWindowKey   = windowKey;
      g_pendingExpiryTime = InpCancelPendingAfterWin ? approxWinEnd : 0;
      PrintFormat("[SB SETUP ARMED] %s %s | Win=%s | Sweep=%s | FVG=[%.5f..%.5f] | Waiting for retest close.",
                  (setup.direction > 0 ? "BUY" : "SELL"), _Symbol, ICT_SilverBulletWindowName(winIdBar1),
                  setup.sweepLabel, setup.fvg.zoneLow, setup.fvg.zoneHigh);
      return;
   }

   // Submit classic ICT Limit Order into the FVG (or immediate market if Ask/Bid is already inside FVG)
   datetime expiryTime = InpCancelPendingAfterWin ? approxWinEnd : 0;
   SubmitSilverBulletOrder(setup, pools, g_lastATR, expiryTime, false);
}

//+------------------------------------------------------------------+
//| Process Retest-Close Confirmation Mode                           |
//+------------------------------------------------------------------+
void ProcessRetestConfirmation(const double atrVal, const MqlDateTime &nyNow)
{
   g_retestBarsWaited++;

   // Expire if too many bars elapsed or window + grace passed
   if(g_retestBarsWaited > InpRetestExpiryBars ||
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

   int dir = g_activeRetest.direction;

   // Invalidate if closed completely through the far side of the FVG
   if((dir > 0 && c1 < g_activeRetest.fvg.zoneLow) ||
      (dir < 0 && c1 > g_activeRetest.fvg.zoneHigh))
   {
      g_activeRetest.valid = false;
      return;
   }

   // Check wick into FVG + directional rejection close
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
      PrintFormat("[SB NEWS BLOCK] Retest skipped during %s.", newsEv);
      if(InpCancelPendingOnNews) g_activeRetest.valid = false;
      return;
   }

   SICT_LiquidityPool pools[];
   ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, false, InpUseAsianHL, InpUseLondonHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools);

   SubmitSilverBulletOrder(g_activeRetest, pools, atrVal, 0, true);
   g_activeRetest.valid = false;
}

//+------------------------------------------------------------------+
//| Compute FVG Target Entry Price                                   |
//+------------------------------------------------------------------+
double GetFVGEntryPrice(const SICT_FVG &fvg)
{
   if(InpFVGEntryPrice == ICT_FVG_CE_50)
      return(fvg.cePrice);

   if(InpFVGEntryPrice == ICT_FVG_EDGE_25)
   {
      double span = fvg.zoneHigh - fvg.zoneLow;
      return((fvg.direction > 0) ? (fvg.zoneHigh - span * 0.25) : (fvg.zoneLow + span * 0.25));
   }

   // ICT_FVG_EDGE: near edge (top of bullish FVG / bottom of bearish FVG)
   return((fvg.direction > 0) ? fvg.zoneHigh : fvg.zoneLow);
}

//+------------------------------------------------------------------+
//| Compute SL, TP, Spread Guard, Lot Size & Place Limit/Market Order|
//+------------------------------------------------------------------+
void SubmitSilverBulletOrder(const SICT_Setup &setup, const SICT_LiquidityPool &pools[],
                             const double atrVal, const datetime expiryTime, const bool forceMarket)
{
   int    digits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop = ICT_GetMinStopDistance(_Symbol);
   if(ask <= 0.0 || bid <= 0.0) return;

   int dir = setup.direction;
   double desiredEntry = NormalizeDouble(GetFVGEntryPrice(setup.fvg), digits);

   bool useMarket = forceMarket;
   double entryPrice = desiredEntry;

   if(!useMarket)
   {
      if(dir > 0)
      {
         if(desiredEntry <= ask - minStop)
         {
            entryPrice = desiredEntry; // Clean BUY_LIMIT below Ask
         }
         else if(ask > setup.fvg.zoneLow && ask <= setup.fvg.zoneHigh + atrVal * 0.15)
         {
            useMarket  = true;         // Price already inside FVG at bar open -> immediate market entry
            entryPrice = ask;
         }
         else
         {
            return; // Price already dropped past FVG or too close to Ask outside zone
         }
      }
      else
      {
         if(desiredEntry >= bid + minStop)
         {
            entryPrice = desiredEntry; // Clean SELL_LIMIT above Bid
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

   // 1. Structural Stop Loss Calculation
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
      PrintFormat("[SB SKIP] Structural SL %.1f pips exceeds InpMaxSLPips %.1f.", slDist / g_pipSize, InpMaxSLPips);
      return;
   }

   slPrice = NormalizeDouble((dir > 0) ? (entryPrice - slDist) : (entryPrice + slDist), digits);

   // 2. Spread & Spread-to-SL Guards
   double spreadPips = ICT_GetCurrentSpreadPips(_Symbol, g_pipSize);
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
      return;

   double slPips = slDist / g_pipSize;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0 && ((spreadPips / slPips) * 100.0) > InpMaxSpreadToSLPct)
      return;

   // 3. Take Profit Calculation (Fixed R:R or Opposing Liquidity Pool + Silver Bullet Min Target Pips)
   double tpDist = slDist * InpDefaultRR;
   if(InpTPMode == ICT_TP_OPPOSING_LIQUIDITY)
   {
      double liqTarget = ICT_FindOpposingLiquidityTarget(dir, entryPrice, slDist,
                                                         InpMinLiquidityRR, InpMaxLiquidityRR, pools);
      if(liqTarget > 0.0)
         tpDist = MathAbs(liqTarget - entryPrice);
   }

   double minTPDist = MathMax(InpMinTargetPips * g_pipSize, minStop);
   if(tpDist < minTPDist) tpDist = minTPDist;

   double tpPrice = NormalizeDouble((dir > 0) ? (entryPrice + tpDist) : (entryPrice - tpDist), digits);

   // 4. Lot Sizing & Margin Check
   double lots = ICT_CalculateLotSize(_Symbol, InpLotMode, InpRiskPercent, InpFixedLots, InpMaxLotSize, slDist);
   if(lots <= 0.0) return;

   ENUM_ORDER_TYPE marginOrderType = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!ICT_CheckFreeMargin(marginOrderType, _Symbol, lots, entryPrice, 0.85))
      return;

   // 5. Submit Order
   bool ok = false;
   if(useMarket)
   {
      ok = (dir > 0)
           ? g_trade.Buy(lots, _Symbol, ask, slPrice, tpPrice, InpTradeComment)
           : g_trade.Sell(lots, _Symbol, bid, slPrice, tpPrice, InpTradeComment);
   }
   else
   {
      // Use GTC on broker side for universal broker compatibility; EA enforces exact expiryTime in OnTick()
      ok = (dir > 0)
           ? g_trade.BuyLimit(lots, entryPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, InpTradeComment)
           : g_trade.SellLimit(lots, entryPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, InpTradeComment);
      if(ok) g_pendingExpiryTime = expiryTime;
   }

   if(ok)
   {
      PrintFormat("[SB %s OK] %s %.2f %s @ %.5f | SL=%.5f (%.1fp) | TP=%.5f (%.2fR) | Sweep=%s | Ret=%u",
                  (useMarket ? "MKT" : "LIMIT"), (dir > 0 ? "BUY" : "SELL"), lots, _Symbol,
                  entryPrice, slPrice, slPips, tpPrice, tpDist / slDist, setup.sweepLabel,
                  g_trade.ResultRetcode());
   }
   else
   {
      PrintFormat("[SB ORDER ERR] %s %.2f %s @ %.5f | Ret=%u (%s)",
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
   int winId = ICT_GetSilverBulletWindow(ny, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);

   int tradesToday = 0, consecLosses = 0;
   ICT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct);

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.10 [%s] | %s %s\n"
      "NY Time: %02d:%02d (%s) | Window: %s\n"
      "News: %s\n"
      "ATR: %.1f pips | Spread: %.1f pips | Pending: %d | Open: %d\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period),
      ny.hour, ny.min, (ICT_IsNewYorkDST_UTC(ICT_BrokerToUTC(TimeCurrent(), g_tcfg)) ? "EDT" : "EST"),
      ICT_SilverBulletWindowName(winId),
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
