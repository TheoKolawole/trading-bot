//+------------------------------------------------------------------+
//|                                  ICT_Futures_SilverBullet_EA.mq5 |
//|  ICT Silver Bullet EA v1.20 for Futures & Index/Gold CFDs (MT5)  |
//|      NQ/USTEC | ES/US500 | YM/US30 | GC/XAUUSD | CL/USOIL        |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.22"
#property description "Purpose-built ICT Silver Bullet EA v1.20 for Futures & Index/Gold CFDs:"
#property description "17:00-NY PDH/PDL, same-day ONH/ONL & 09:30 OR, MTF EQH/EQL & swings, V/W MSS,"
#property description "OB+FVG, Index SMT, unswept DOL & barrier guard, smart 2-tier news & EOD flatten."

#include <Trade\Trade.mqh>
#include <ICTFutures\ICTFutures_Time.mqh>
#include <ICTFutures\ICTFutures_Structure.mqh>
#include <ICTFutures\ICTFutures_Risk.mqh>
#include <ICTFutures\ICTFutures_NewsFilter.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== Instrument Units & Broker Timezone (Auto US DST) ==="
input ENUM_FUT_UNIT_MODE   InpUnitMode              = FUT_UNIT_HANDLES;        // Price Unit (Handles = 1.00 pt, Ticks = TickSize)
input int                  InpBrokerBaseGMTOffset   = 0;                       // Broker Winter GMT Offset (Exness=0, EET=2, NY=-5)
input ENUM_FUT_BROKER_DST  InpBrokerDSTMode         = FUT_DST_NONE;            // Broker DST Mode (Exness=NONE, CME/US=US)

input group "=== Futures Silver Bullet 1-Hour NY Windows & EOD ==="
input bool                 InpTradeLondonSB         = false;                   // Enable London Open SB (03:00 - 04:00 NY; best for Gold)
input bool                 InpTradeNYAMSB           = true;                    // Enable NY AM SB (10:00 - 11:00 NY; primary NQ/ES window)
input bool                 InpTradeNYPMSB           = false;                   // Enable NY PM SB (14:00 - 15:00 NY; hard 15:00 cutoff)
input int                  InpWindowGraceMinutes    = 20;                      // Lon/NYAM Grace Minutes After Window End for Fill
input bool                 InpCancelPendingAfterWin = true;                    // Cancel Unfilled Pending/Retest After Window + Grace
input int                  InpMaxTradesPerWindow    = 1;                       // Max Filled Trades Per Silver Bullet Window
input bool                 InpAvoidMonday           = true;                    // ICT Weekly Profile: Skip Monday Accumulation Chop
input bool                 InpAvoidFridayAllDay     = true;                    // ICT Weekly Profile: Skip Friday TGIF Retracement Chop
input bool                 InpAvoidFridayNYPM       = true;                    // Skip Friday NY PM Silver Bullet Window
input bool                 InpFlattenBeforeEOD      = true;                    // Flatten All Positions Before CME/NYSE Daily Close
input int                  InpFlattenHourNY         = 16;                      // EOD Flatten Hour (NY Time, 16 = 4 PM NY)
input int                  InpFlattenMinNY          = 45;                      // EOD Flatten Minute (NY Time, 45 = 16:45 NY)
input int                  InpNoEntryMinsBeforeFlat = 75;                      // Block New Entries Within N Mins of EOD Flatten (0=Off)

input group "=== Futures MTF Liquidity, EQH/EQL, SMT, MSS & FVG ==="
input bool                 InpRequireLiquiditySweep = true;                    // Require Pre/In-Window Liquidity Sweep
input int                  InpSweepLookbackBars     = 18;                      // Liquidity Sweep Lookback (Closed LTF Bars)
input double               InpMinSweepUnits         = 1.0;                     // Min Wick Penetration Beyond Pool (Handles/Ticks)
input bool                 InpSweepRequireReclaim   = false;                   // Require Strict Turtle-Soup Reclaim Close (Optional)
input bool                 InpUsePDHL               = true;                    // Liquidity: True 17:00-NY Previous Day High/Low
input bool                 InpUseOvernightHL        = true;                    // Liquidity: Same-Day Overnight Globex (18:00-09:30 NY)
input bool                 InpUseOpeningRangeHL     = true;                    // Liquidity: Same-Day 09:30-10:00 NY Opening Range
input bool                 InpUseLondonHL           = true;                    // Liquidity: Same-Day London Session (02:00-05:00 NY)
input bool                 InpUseNYAMAndLunchHL     = true;                    // Liquidity: Same-Day NY AM & Lunch H/L (for PM SB)
input bool                 InpUseSwingLiquidity     = true;                    // Liquidity: Confirmed Structural Fractal Swings
input ENUM_TIMEFRAMES      InpStructureTF           = PERIOD_CURRENT;          // Structural Swing & EQH/EQL Timeframe (0 = Chart TF)
input bool                 InpUseEQHL               = false;                   // Liquidity: Relative Equal Highs / Lows (EQH/EQL; Opt-In)
input double               InpEQHLToleranceATR      = 0.20;                    // EQH/EQL Max Price Tolerance (x Structure ATR)
input int                  InpSwingLookbackBars     = 48;                      // Swing Lookback (Structure TF Bars)
input int                  InpSwingLeft             = 2;                       // Fractal Swing Left Bars
input int                  InpSwingRight            = 2;                       // Fractal Swing Right Bars
input ENUM_FUT_SMT_MODE    InpSMTMode               = FUT_SMT_LIVE_TAG;        // Index SMT Divergence (USTEC <-> US500)
input string               InpSMTSymbol             = "";                      // Custom SMT Sibling Symbol (Empty = Auto-Detect)
input bool                 InpRequireMSS            = true;                    // Require Closed-Bar Market Structure Shift (MSS)
input int                  InpMSSMaxLookbackBars    = 24;                      // Max Bars Back to Locate Pre-Impulse MSS Swing
input double               InpMinDispBodyATR        = 0.75;                    // Displacement Candle Min Body (x ATR)
input double               InpMinDispBodyRatio      = 0.45;                    // Displacement Candle Min Body / Range Ratio
input double               InpMinFVGATR             = 0.20;                    // Minimum FVG Size (x ATR)
input double               InpMinFVGUnits           = 2.0;                     // Minimum FVG Size (Handles/Ticks)
input bool                 InpRequirePremiumDisc    = false;                   // Require Discount (Buy) / Premium (Sell) Entry
input bool                 InpRequireOBConfluence   = false;                   // Require FVG Order Block Confluence (OB=1)

input group "=== Optional Directional Bias (ICT Structure / EMA / Opens) ==="
input ENUM_FUT_BIAS_MODE   InpBiasMode              = FUT_BIAS_NONE;           // Directional Bias Mode
input ENUM_TIMEFRAMES      InpBiasHTF               = PERIOD_H1;               // HTF Bias Timeframe (H1 for M5, H4 for M15)
input int                  InpBiasFastEMA           = 20;                      // HTF Fast EMA Period (for EMA bias modes)
input int                  InpBiasSlowEMA           = 50;                      // HTF Slow EMA Period (for EMA bias modes)
input bool                 InpEnforceBiasInNYPMOnly = false;                   // Enforce Directional Bias Only in NY PM Window

input group "=== Entry Execution, Structural SL, DOL & Barrier Guard ==="
input ENUM_FUT_ENTRY_STYLE InpEntryStyle            = FUT_ENTRY_RETEST_CLOSE;  // Entry Style (Retest-Close Recommended vs Limit)
input ENUM_FUT_FVG_PRICE   InpFVGEntryPrice         = FUT_FVG_EDGE;            // Limit Mode: FVG Entry Level
input int                  InpRetestExpiryBars      = 10;                      // Retest Mode: Max Bars to Wait for Retest Close
input double               InpMaxRetestChaseFVG     = 0.0;                     // Retest Mode: Max Close Chase Beyond FVG (x Span, 0=Off)
input double               InpInvalidatePreFillRR   = 1.5;                     // Limit Mode: Cancel if Price Runs X R Pre-Fill
input ENUM_FUT_SL_MODE     InpSLMode                = FUT_SL_SWEEP_EXTREME;    // Stop Loss Mode (Sweep Extreme Recommended)
input double               InpSLBufferATR           = 0.20;                    // Extra Buffer Beyond Structural SL (x ATR)
input double               InpSLATRMultiple         = 2.0;                     // SL ATR Multiple (SL_ATR_MULTIPLE mode)
input double               InpMinSLUnits            = 8.0;                     // Minimum Stop Loss (Handles/Ticks)
input double               InpMinSLATR              = 0.75;                    // Minimum Structural SL Floor (x ATR; skips micro chop)
input double               InpMaxSLUnits            = 0.0;                     // Maximum Stop Loss Cap (Handles/Ticks; 0 = Off)
input double               InpMaxSLATR              = 4.0;                     // Maximum Stop Loss Cap (x ATR; 0 = Off)
input ENUM_FUT_TP_MODE     InpTPMode                = FUT_TP_FIXED_RR;         // Take Profit Mode
input double               InpDefaultRR             = 2.2;                     // Default Risk:Reward Multiple
input double               InpMinTargetUnits        = 15.0;                    // ICT Silver Bullet Min Target (Handles: 15 NQ, 5 ES/XAU)
input bool                 InpRequireOpposingDOL    = false;                   // Require Unswept Opposing Liquidity >= MinTargetUnits
input double               InpMinMajorBarrierRR     = 0.0;                     // Veto if Unswept Major Pool Blocks < X R (0 = Off)
input double               InpMinLiquidityRR        = 1.8;                     // Min R:R for Opposing Liquidity Target
input double               InpMaxLiquidityRR        = 3.5;                     // Max R:R for Opposing Liquidity Target

input group "=== Trade Management (Partial TP, Break-Even, Trailing) ==="
input bool                 InpUsePartialTP          = false;                   // Close Partial Volume at Trigger R
input double               InpPartialTriggerR       = 1.3;                     // Partial TP Trigger (R)
input double               InpPartialClosePct       = 50.0;                    // Partial Close Percentage (%)
input bool                 InpUseBreakEven          = false;                   // Move SL to Break-Even at Trigger R
input double               InpBETriggerR            = 1.3;                     // Break-Even Trigger (R)
input double               InpBELockR               = 0.10;                    // Break-Even Locked Profit (R)
input bool                 InpUseATRTrail           = false;                   // Enable ATR Trailing Stop
input double               InpTrailStartR           = 1.8;                     // Trailing Activation (R)
input double               InpTrailDistATR          = 1.5;                     // Trailing Distance (x ATR)
input double               InpTrailStepATR          = 0.25;                    // Minimum Trail Step (x ATR)

input group "=== Economic Calendar High-Impact News Filter ==="
input bool                 InpUseNewsFilter         = true;                    // Enable High-Impact News Blackout Filter
input bool                 InpSmartNewsTiering      = true;                    // Smart 2-Tier Filter (Ignores EIA Oil/Auctions on Indices)
input int                  InpNewsMinsBefore        = 30;                      // Tier-1 Blackout Minutes BEFORE News Release
input int                  InpNewsMinsAfter         = 15;                      // Tier-1 Blackout Minutes AFTER News Release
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
input int                  InpMaxTradesPerDay       = 2;                       // Max Entries Per Day on This Symbol
input int                  InpMaxConsecLossesDay    = 2;                       // Pause Symbol After N Consecutive Losses Today
input int                  InpMaxPortfolioPositions = 2;                       // Max Simultaneous Open Positions (This Magic)
input int                  InpMaxGlobalTrades       = 4;                       // Max Simultaneous Active Trades (All EAs, 0 = Off)
input int                  InpMaxTradesPerSymbolAll = 0;                       // Max Active Trades Per Symbol (All EAs, 0 = Off)
input double               InpMaxDailyLossPct       = 2.0;                     // Daily Account Loss Circuit Breaker (%, 0 = Off)
input double               InpDailyProfitLockPct    = 0.0;                     // Optional Prop-Firm Daily Profit Lock (%, 0 = Off)
input ulong                InpMaxSlippagePoints     = 50;                      // Max Deviation / Slippage (Points)
input bool                 InpAllowLiveTrading      = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong                InpMagicNumber           = 630200;                  // EA Magic Number (Unique for Futures Silver Bullet)
input string               InpTradeComment          = "ICT_Fut_SB";            // Order Comment
input bool                 InpDrawVisuals           = true;                    // Draw FVG/MSS/Sweep on Chart
input bool                 InpShowChartHUD          = true;                    // Display Status HUD on Chart

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade          g_trade;
SFUT_TimeConfig g_tcfg;
CFUT_NewsFilter g_news;

int             g_hATR      = INVALID_HANDLE;
int             g_hBiasFast = INVALID_HANDLE;
int             g_hBiasSlow = INVALID_HANDLE;

double          g_unitSize          = 1.0;
double          g_lastATR           = 0.0;
string          g_smtSymbol         = "";
datetime        g_lastBarTime       = 0;
datetime        g_lastHudTime       = 0;
datetime        g_lastSetupFVGTime  = 0;
datetime        g_pendingExpiryTime = 0;
bool            g_dailyHalted       = false;
string          g_haltReason        = "";

SFUT_Setup      g_activeRetest;
int             g_retestBarsWaited  = 0;
int             g_retestWindowId    = 0;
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
      Print("[CONFIG ERROR] Futures Silver Bullet requires M1, M5, or M15 chart timeframe.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpSwingLeft < 1 || InpSwingRight < 1 || InpDefaultRR <= 0.0)
   {
      Print("[CONFIG ERROR] Invalid ATR, swing, or R:R parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   bool usesHTFEMA    = (InpBiasMode == FUT_BIAS_HTF_EMA || InpBiasMode == FUT_BIAS_HTF_AND_0830);
   bool usesHTFStruct = (InpBiasMode == FUT_BIAS_HTF_STRUCTURE || InpBiasMode == FUT_BIAS_STRUCT_AND_0830);
   if((usesHTFEMA || usesHTFStruct) && PeriodSeconds(InpBiasHTF) <= PeriodSeconds(_Period))
   {
      PrintFormat("[CONFIG ERROR] InpBiasHTF (%s) must be higher than chart timeframe (%s).",
                  EnumToString(InpBiasHTF), EnumToString(_Period));
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(usesHTFEMA && (InpBiasFastEMA <= 0 || InpBiasSlowEMA <= InpBiasFastEMA))
   {
      Print("[CONFIG ERROR] Invalid HTF EMA periods.");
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

   if(usesHTFEMA)
   {
      g_hBiasFast = iMA(_Symbol, InpBiasHTF, InpBiasFastEMA, 0, MODE_EMA, PRICE_CLOSE);
      g_hBiasSlow = iMA(_Symbol, InpBiasHTF, InpBiasSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
      if(g_hBiasFast == INVALID_HANDLE || g_hBiasSlow == INVALID_HANDLE)
      {
         ReleaseHandles();
         return(INIT_FAILED);
      }
   }

   g_smtSymbol = "";
   if(InpSMTMode == FUT_SMT_STRICT_FILTER || (InpSMTMode == FUT_SMT_LIVE_TAG && BotBridge_IsLiveRuntime()))
   {
      g_smtSymbol = FUT_ResolveSMTSymbol(_Symbol, InpSMTSymbol);
      if(StringLen(g_smtSymbol) > 0)
         SymbolSelect(g_smtSymbol, true);
   }

   ZeroMemory(g_activeRetest);
   g_activeRetest.valid = false;
   g_lastBarTime = iTime(_Symbol, _Period, 0);

   g_news.Init(_Symbol, InpUseNewsFilter, InpNewsMinsBefore, InpNewsMinsAfter,
               InpIncludeMediumNews, InpNewsCurrencies, InpSmartNewsTiering);
   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, FUT_GetSpreadInUnits(_Symbol, g_unitSize), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                          StringFormat("%s | Entry=%s | Risk=%.2f%% | Unit=%.4f",
                                       InpTradeComment, EnumToString(InpEntryStyle), InpRiskPercent, g_unitSize),
                          StringFormat("{\"comment\":\"%s\",\"entry_style\":\"%s\",\"bias_mode\":\"%s\",\"unit_size\":%.4f,"
                                       "\"structure_tf\":\"%s\",\"risk_pct\":%.2f,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\","
                                       "\"default_rr\":%.2f,\"win_lon\":%s,\"win_nyam\":%s,\"win_nypm\":%s,"
                                       "\"eod_flatten\":%s,\"use_partial\":%s,\"use_be\":%s,\"use_trail\":%s,"
                                       "\"news_filter\":%s,\"smt\":\"%s\",\"max_trades_day\":%d,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpEntryStyle),
                                       EnumToString(InpBiasMode), g_unitSize, EnumToString(InpStructureTF),
                                       InpRiskPercent, EnumToString(InpSLMode), EnumToString(InpTPMode),
                                       InpDefaultRR, BotBridge_JsonBool(InpTradeLondonSB),
                                       BotBridge_JsonBool(InpTradeNYAMSB), BotBridge_JsonBool(InpTradeNYPMSB),
                                       BotBridge_JsonBool(InpFlattenBeforeEOD), BotBridge_JsonBool(InpUsePartialTP),
                                       BotBridge_JsonBool(InpUseBreakEven), BotBridge_JsonBool(InpUseATRTrail),
                                       BotBridge_JsonBool(InpUseNewsFilter),
                                       BotBridge_JsonEscape(StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
                                       InpMaxTradesPerDay, InpMaxDailyLossPct));

   PrintFormat("[INIT OK] %s v1.20 | %s %s (Struct=%s, SMT=%s) | Unit=%.4f | Win(Lon=%d NYAM=%d NYPM=%d) | News=%d(Smart=%d) | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period), EnumToString(InpStructureTF),
               (StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"), g_unitSize,
               (int)InpTradeLondonSB, (int)InpTradeNYAMSB, (int)InpTradeNYPMSB,
               (int)InpUseNewsFilter, (int)InpSmartNewsTiering, InpMagicNumber);

   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   ReleaseHandles();
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      Comment("");
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

void ReleaseHandles()
{
   if(g_hATR      != INVALID_HANDLE) { IndicatorRelease(g_hATR);      g_hATR      = INVALID_HANDLE; }
   if(g_hBiasFast != INVALID_HANDLE) { IndicatorRelease(g_hBiasFast); g_hBiasFast = INVALID_HANDLE; }
   if(g_hBiasSlow != INVALID_HANDLE) { IndicatorRelease(g_hBiasSlow); g_hBiasSlow = INVALID_HANDLE; }
}

bool IsTooCloseToEODFlatten(const MqlDateTime &ny)
{
   if(!InpFlattenBeforeEOD || InpNoEntryMinsBeforeFlat <= 0)
      return(false);
   int mNow  = FUT_NYMinutesOfDay(ny);
   int mFlat = InpFlattenHourNY * 60 + InpFlattenMinNY;
   return(mNow >= (mFlat - InpNoEntryMinsBeforeFlat) && mNow < (18 * 60));
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   if(Bars(_Symbol, _Period) < MathMax(InpSwingLookbackBars, 60))
      return;

   // 1. Mandatory EOD Flatten (prevents overnight futures maintenance / cash-close gap exposure)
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

   // 2. Manage open positions (Persistent 1R Partial TP, Break-Even, ATR Trailing)
   FUT_ManageOpenPositions(g_trade, _Symbol, InpMagicNumber,
                           InpUsePartialTP, InpPartialTriggerR, InpPartialClosePct,
                           InpUseBreakEven, InpBETriggerR, InpBELockR,
                           InpUseATRTrail, g_lastATR, InpTrailStartR, InpTrailDistATR, InpTrailStepATR,
                           g_partialDoneTickets);

   // 3. Manage pending limit order invalidation & expiry
   if(FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
   {
      if(InpCancelPendingAfterWin && g_pendingExpiryTime == 0)
      {
         MqlDateTime nyCur;
         TimeToStruct(FUT_BrokerToNY(TimeCurrent(), g_tcfg), nyCur);
         if(FUT_GetSilverBulletWindow(nyCur, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB) == 0)
            FUT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "Outside SB window after restart");
      }
      FUT_ManagePendingInvalidation(g_trade, _Symbol, InpMagicNumber,
                                    InpInvalidatePreFillRR, g_pendingExpiryTime);
   }

   // 4. Closed-bar evaluation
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

   if(BotBridge_IsLiveRuntime())
   {
      string newsH = g_news.GetHUDStatus(TimeCurrent());
      string st = g_dailyHalted ? "HALTED" : ((StringFind(newsH, "BLACKOUT") == 0) ? "NEWS_BLACKOUT" : "ACTIVE");
      BotBridge_Heartbeat(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                          st, newsH, FUT_GetSpreadInUnits(_Symbol, g_unitSize), g_lastATR);
   }
}

//+------------------------------------------------------------------+
//| Count filled deals in the active Silver Bullet window            |
//+------------------------------------------------------------------+
int CountFilledInWindow(const datetime winStartBroker, const datetime winEndBroker)
{
   int count = 0;
   if(!HistorySelect(winStartBroker, winEndBroker + 3600)) return(0);
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetInteger(t, DEAL_ENTRY) == DEAL_ENTRY_IN) count++;
   }
   return(count);
}

//+------------------------------------------------------------------+
//| Optional Bias (+1 Bull, -1 Bear, 0 Both Allowed, 99 Conflict)    |
//+------------------------------------------------------------------+
int EvaluateBias(const datetime refBrokerTime)
{
   if(InpBiasMode == FUT_BIAS_NONE)
      return(0);

   int htfBias = 0;
   if(InpBiasMode == FUT_BIAS_HTF_EMA || InpBiasMode == FUT_BIAS_HTF_AND_0830)
   {
      if(Bars(_Symbol, InpBiasHTF) < InpBiasSlowEMA + 5) return(99);
      double f[], s[];
      ArraySetAsSeries(f, true);
      ArraySetAsSeries(s, true);
      if(CopyBuffer(g_hBiasFast, 0, 0, 3, f) < 3 || CopyBuffer(g_hBiasSlow, 0, 0, 3, s) < 3)
         return(99);
      if(f[1] > s[1])      htfBias = 1;
      else if(f[1] < s[1]) htfBias = -1;
      else                 return(99);
   }
   else if(InpBiasMode == FUT_BIAS_HTF_STRUCTURE || InpBiasMode == FUT_BIAS_STRUCT_AND_0830)
   {
      htfBias = FUT_EvaluateHTFStructureBias(_Symbol, InpBiasHTF);
      if(htfBias == 99) return(99);
   }

   int openBias = 0;
   if(InpBiasMode == FUT_BIAS_NY_MIDNIGHT || InpBiasMode == FUT_BIAS_NY_0830_OPEN ||
      InpBiasMode == FUT_BIAS_NY_0930_OPEN || InpBiasMode == FUT_BIAS_HTF_AND_0830 ||
      InpBiasMode == FUT_BIAS_STRUCT_AND_0830)
   {
      int targetMin = 0;
      if(InpBiasMode == FUT_BIAS_NY_0830_OPEN ||
         InpBiasMode == FUT_BIAS_HTF_AND_0830 ||
         InpBiasMode == FUT_BIAS_STRUCT_AND_0830)
         targetMin = 8 * 60 + 30;
      else if(InpBiasMode == FUT_BIAS_NY_0930_OPEN)
         targetMin = 9 * 60 + 30;

      double refOpen = FUT_GetNYReferenceOpen(_Symbol, _Period, refBrokerTime, g_tcfg, targetMin);
      double cl1     = iClose(_Symbol, _Period, 1);
      if(refOpen <= 0.0 || cl1 <= 0.0) return(99);
      openBias = (cl1 < refOpen) ? 1 : ((cl1 > refOpen) ? -1 : 99);
   }

   if(InpBiasMode == FUT_BIAS_HTF_EMA || InpBiasMode == FUT_BIAS_HTF_STRUCTURE)
      return(htfBias);
   if(InpBiasMode == FUT_BIAS_HTF_AND_0830 || InpBiasMode == FUT_BIAS_STRUCT_AND_0830)
      return((htfBias == openBias && htfBias != 0) ? htfBias : 99);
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
   MqlDateTime nyNow, nyBar1;
   TimeToStruct(FUT_BrokerToNY(TimeCurrent(), g_tcfg), nyNow);
   TimeToStruct(FUT_BrokerToNY(closedBarTime, g_tcfg), nyBar1);

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      int wChk = FUT_GetSilverBulletWindow(nyBar1, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);
      if(wChk > 0)
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                                     "PAUSED_BY_DASHBOARD", FUT_SilverBulletWindowName(wChk));
      return;
   }

   if(g_activeRetest.valid)
      ProcessRetestConfirmation(g_lastATR, nyNow);

   int winIdBar1 = FUT_GetSilverBulletWindow(nyBar1, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);
   if(winIdBar1 == 0) return;

   if(InpAvoidMonday && nyBar1.day_of_week == 1)
      return;
   if(InpAvoidFridayAllDay && nyBar1.day_of_week == 5)
      return;
   if(InpAvoidFridayNYPM && nyBar1.day_of_week == 5 && winIdBar1 == 3)
      return;
   if(IsTooCloseToEODFlatten(nyNow))
      return;

   if(FUT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0 ||
      FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
      return;

   if(InpMaxPortfolioPositions > 0 && FUT_CountPortfolioPositions(InpMagicNumber) >= InpMaxPortfolioPositions)
      return;

   // Hard 15:00 NY cutoff for NY PM window (winId == 3)
   int graceMins = (winIdBar1 == 3) ? 0 : MathMax(0, InpWindowGraceMinutes);
   datetime approxWinStart = closedBarTime - (datetime)(nyBar1.min * 60 + nyBar1.sec);
   datetime approxWinEnd   = approxWinStart + 3600 + (datetime)(graceMins * 60);

   if(CountFilledInWindow(approxWinStart, approxWinEnd) >= InpMaxTradesPerWindow)
      return;

   int tradesToday = 0, consecLosses = 0;
   FUT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);
   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay) return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay)
   {
      BotBridge_LogRiskGuard(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                             "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay),
                             StringFormat("{\"consec_losses\":%d,\"limit\":%d}", consecLosses, InpMaxConsecLossesDay));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                                  "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay));
      return;
   }

   double dailyPnLPct = 0.0;
   string haltReason  = "";
   if(FUT_IsDailyGuardTriggered(InpMaxDailyLossPct, InpDailyProfitLockPct, dailyPnLPct, haltReason))
   {
      g_dailyHalted = true;
      g_haltReason  = haltReason;
      PrintFormat("[FUT GUARD %s] Daily P&L %.2f%% triggered. Blocking new entries.", haltReason, dailyPnLPct);
      BotBridge_LogRiskGuard(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                             "DAILY_GUARD_" + haltReason, StringFormat("%.2f%%", dailyPnLPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"guard\":\"%s\"}", dailyPnLPct, haltReason));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                                  "DAILY_GUARD_" + haltReason, StringFormat("%.2f%%", dailyPnLPct));
      return;
   }
   g_dailyHalted = false;
   g_haltReason  = "";

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   string activeNews = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), activeNews))
   {
      PrintFormat("[FUT SB NEWS BLOCK] Skipping new setup during %s.", activeNews);
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                                  "NEWS_BLACKOUT", activeNews);
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_CheckPortfolioCaps(_Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period, pfReason, pfDetail);
      return;
   }

   int biasFilter = (InpEnforceBiasInNYPMOnly && winIdBar1 != 3) ? 0 : EvaluateBias(closedBarTime);
   if(biasFilter == 99) return;

   SFUT_LiquidityPool pools[];
   FUT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, false, InpUseOvernightHL, InpUseOpeningRangeHL,
                             InpUseLondonHL, InpUseNYAMAndLunchHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools,
                             InpStructureTF, InpUseEQHL, InpEQHLToleranceATR);

   SFUT_Setup setup;
   ZeroMemory(setup);
   setup.valid = false;

   int dirs[2] = {1, -1};
   for(int d = 0; d < 2 && !setup.valid; d++)
   {
      int dir = dirs[d];
      if(biasFilter != 0 && biasFilter != dir) continue;

      SFUT_SweepEvent sweep;
      ZeroMemory(sweep);
      sweep.valid = false;
      if(InpRequireLiquiditySweep)
      {
         if(!FUT_DetectLiquiditySweep(_Symbol, _Period, pools, InpSweepLookbackBars,
                                      InpMinSweepUnits * g_unitSize, InpSweepRequireReclaim, dir, sweep, 2))
            continue;
      }

      bool hasSMT = false;
      if(sweep.valid && StringLen(g_smtSymbol) > 0 && Bars(g_smtSymbol, _Period) >= 50)
      {
         hasSMT = FUT_CheckSMTDivergence(_Symbol, g_smtSymbol, _Period, dir, sweep);
         if(InpSMTMode == FUT_SMT_STRICT_FILTER && !hasSMT)
            continue;
      }

      for(int fvgBar = 1; fvgBar <= 2; fvgBar++)
      {
         if(sweep.valid && sweep.sweepBarIndex < fvgBar + 1)
            continue;

         SFUT_FVG fvg;
         if(!FUT_DetectFVGAtBar(_Symbol, _Period, fvgBar, dir, g_lastATR, g_unitSize,
                                InpMinFVGATR, InpMinFVGUnits, InpMinDispBodyATR, InpMinDispBodyRatio, fvg))
            continue;

         if(InpRequireOBConfluence && !fvg.hasOBConfluence)
            continue;

         if(fvg.thirdBarTime == g_lastSetupFVGTime)
            continue;

         MqlDateTime fvgNY;
         TimeToStruct(FUT_BrokerToNY(fvg.thirdBarTime, g_tcfg), fvgNY);
         if(FUT_GetSilverBulletWindow(fvgNY, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB) != winIdBar1)
            continue;

         double mssLevel = 0.0;
         if(InpRequireMSS)
         {
            if(!FUT_ConfirmMSS(_Symbol, _Period, dir, fvgBar, InpMSSMaxLookbackBars,
                               InpSwingLeft, InpSwingRight, mssLevel,
                               (sweep.valid ? sweep.sweepBarIndex : 0)))
               continue;
         }

         double legExtreme = (dir > 0) ? iHigh(_Symbol, _Period, 1) : iLow(_Symbol, _Period, 1);
         for(int k = 1; k <= fvgBar + 1; k++)
         {
            if(dir > 0 && iHigh(_Symbol, _Period, k) > legExtreme) legExtreme = iHigh(_Symbol, _Period, k);
            if(dir < 0 && iLow(_Symbol,  _Period, k) < legExtreme) legExtreme = iLow(_Symbol,  _Period, k);
         }

         double rangeLow  = (dir > 0) ? (sweep.valid ? MathMin(sweep.sweepExtreme, fvg.candle1Low) : fvg.candle1Low)
                                      : legExtreme;
         double rangeHigh = (dir > 0) ? legExtreme
                                      : (sweep.valid ? MathMax(sweep.sweepExtreme, fvg.candle1High) : fvg.candle1High);

         double plannedEntry = GetFVGEntryPrice(fvg);
         if(!FUT_CheckDealingRange(dir, plannedEntry, rangeLow, rangeHigh, InpRequirePremiumDisc, false))
            continue;

         if(InpRequireOpposingDOL &&
            !FUT_HasUnsweptOpposingDOL(dir, plannedEntry, InpMinTargetUnits * g_unitSize, pools))
            continue;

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
         setup.hasSMT       = hasSMT;
         break;
      }
   }

   if(!setup.valid) return;

   g_lastSetupFVGTime = setup.fvg.thirdBarTime;
   FUT_DrawSetupVisuals("FSB", setup, approxWinEnd, InpDrawVisuals);

   if(InpEntryStyle == FUT_ENTRY_RETEST_CLOSE)
   {
      g_activeRetest      = setup;
      g_retestBarsWaited  = 0;
      g_retestWindowId    = winIdBar1;
      g_pendingExpiryTime = InpCancelPendingAfterWin ? approxWinEnd : 0;
      PrintFormat("[FUT SB ARMED] %s %s | Win=%s | Sweep=%s | OB=%d SMT=%d | FVG=[%.2f..%.2f]",
                  (setup.direction > 0 ? "BUY" : "SELL"), _Symbol, FUT_SilverBulletWindowName(winIdBar1),
                  setup.sweepLabel, (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT,
                  setup.fvg.zoneLow, setup.fvg.zoneHigh);
      BotBridge_LogEvent("SETUP_ARMED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (setup.direction > 0 ? "BUY" : "SELL"),
                         StringFormat("%s | Sweep=%s | OB=%d | SMT=%d",
                                      FUT_SilverBulletWindowName(winIdBar1), setup.sweepLabel,
                                      (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT),
                         StringFormat("{\"window\":\"%s\",\"sweep\":\"%s\",\"ob\":%s,\"smt\":%s,\"fvg_units\":%.2f,\"atr_units\":%.2f}",
                                      FUT_SilverBulletWindowName(winIdBar1), setup.sweepLabel,
                                      (setup.fvg.hasOBConfluence ? "true" : "false"),
                                      (setup.hasSMT ? "true" : "false"),
                                      (g_unitSize > 0.0 ? (setup.fvg.zoneHigh - setup.fvg.zoneLow) / g_unitSize : 0.0),
                                      (g_unitSize > 0.0 ? g_lastATR / g_unitSize : 0.0)));
      return;
   }

   datetime expiryTime = InpCancelPendingAfterWin ? approxWinEnd : 0;
   SubmitOrder(setup, pools, g_lastATR, expiryTime, false);
}

void ProcessRetestConfirmation(const double atrVal, const MqlDateTime &nyNow)
{
   g_retestBarsWaited++;
   int curNYMins = FUT_NYMinutesOfDay(nyNow);
   bool nypmPastCutoff = (g_retestWindowId == 3 && curNYMins >= (15 * 60));

   if(nypmPastCutoff || FUT_IsNYLunchMin(curNYMins) || IsTooCloseToEODFlatten(nyNow) ||
      g_retestBarsWaited > InpRetestExpiryBars ||
      (g_pendingExpiryTime > 0 && TimeCurrent() >= g_pendingExpiryTime))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (g_activeRetest.direction > 0 ? "BUY" : "SELL"), "RETEST_EXPIRED_OR_CUTOFF");
      g_activeRetest.valid = false;
      return;
   }
   if(FUT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0)
   {
      g_activeRetest.valid = false;
      return;
   }

   double o1 = iOpen(_Symbol,  _Period, 1);
   double h1 = iHigh(_Symbol,  _Period, 1);
   double l1 = iLow(_Symbol,   _Period, 1);
   double c1 = iClose(_Symbol, _Period, 1);
   int dir   = g_activeRetest.direction;

   if(dir > 0 && h1 > g_activeRetest.rangeHigh) g_activeRetest.rangeHigh = h1;
   if(dir < 0 && l1 < g_activeRetest.rangeLow)  g_activeRetest.rangeLow  = l1;

   if((dir > 0 && (c1 < g_activeRetest.fvg.zoneLow  || l1 < g_activeRetest.sweepExtreme)) ||
      (dir < 0 && (c1 > g_activeRetest.fvg.zoneHigh || h1 > g_activeRetest.sweepExtreme)))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "FVG_OR_SWEEP_INVALIDATED");
      g_activeRetest.valid = false;
      return;
   }

   bool retested = false;
   if(dir > 0 && l1 <= g_activeRetest.fvg.zoneHigh && c1 > o1 && c1 > g_activeRetest.fvg.zoneLow)
      retested = true;
   if(dir < 0 && h1 >= g_activeRetest.fvg.zoneLow && c1 < o1 && c1 < g_activeRetest.fvg.zoneHigh)
      retested = true;

   if(!retested) return;

   double fvgSpan   = MathMax(g_activeRetest.fvg.zoneHigh - g_activeRetest.fvg.zoneLow,
                              SymbolInfoDouble(_Symbol, SYMBOL_POINT));
   double chaseDist = (dir > 0) ? (c1 - g_activeRetest.fvg.zoneHigh)
                                : (g_activeRetest.fvg.zoneLow - c1);
   double maxChase  = MathMin(MathMax(fvgSpan * InpMaxRetestChaseFVG, atrVal * 1.00), atrVal * 1.45);
   if(InpMaxRetestChaseFVG > 0.0 && chaseDist > maxChase)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("RETEST_CHASE_BLOCKED: %.1fu > %.1fu", chaseDist / g_unitSize, maxChase / g_unitSize),
                         StringFormat("{\"chase_units\":%.2f,\"max_chase_units\":%.2f,\"bars_waited\":%d}",
                                      chaseDist / g_unitSize, maxChase / g_unitSize, g_retestBarsWaited));
      return;
   }

   if(!FUT_CheckRetestDealingRange(dir, c1, g_activeRetest.rangeLow, g_activeRetest.rangeHigh,
                                   InpRequirePremiumDisc))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "RETEST_DEALING_RANGE",
                         StringFormat("{\"close\":%.2f,\"range_low\":%.2f,\"range_high\":%.2f,\"bars_waited\":%d}",
                                      c1, g_activeRetest.rangeLow, g_activeRetest.rangeHigh, g_retestBarsWaited));
      return;
   }

   string newsEv = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
   {
      PrintFormat("[FUT SB NEWS BLOCK] Retest skipped during %s.", newsEv);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "RETEST_NEWS_BLOCKED: " + newsEv);
      if(InpCancelPendingOnNews) g_activeRetest.valid = false;
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_CheckPortfolioCaps(_Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), pfReason + ": " + pfDetail);
      g_activeRetest.valid = false;
      return;
   }

   SFUT_LiquidityPool pools[];
   FUT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, false, InpUseOvernightHL, InpUseOpeningRangeHL,
                             InpUseLondonHL, InpUseNYAMAndLunchHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools,
                             InpStructureTF, InpUseEQHL, InpEQHLToleranceATR);

   SubmitOrder(g_activeRetest, pools, atrVal, 0, true);
   g_activeRetest.valid = false;
}

double GetFVGEntryPrice(const SFUT_FVG &fvg)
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
   double desiredEntry = NormalizeDouble(GetFVGEntryPrice(setup.fvg), digits);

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

   // Skip micro-noise setups (< MinSLATR or < 70% of MinSLUnits) instead of inflating SL & TP
   double minSLDist = MathMax(InpMinSLUnits * g_unitSize, minStop);
   double minATRSL  = (InpMinSLATR > 0.0 && atrVal > 0.0) ? (atrVal * InpMinSLATR) : 0.0;
   if((minATRSL > 0.0 && slDist < minATRSL) || slDist < minSLDist * 0.70)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_MICRO_CHOP: %.1fu (%.2fx ATR)", slDist / g_unitSize, (atrVal > 0.0 ? slDist / atrVal : 0.0)));
      return;
   }
   if(slDist < minSLDist) slDist = minSLDist;

   if(InpMaxSLUnits > 0.0 && slDist > (InpMaxSLUnits * g_unitSize))
   {
      PrintFormat("[FUT SB SKIP] SL %.1f units > MaxSLUnits %.1f.", slDist / g_unitSize, InpMaxSLUnits);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("SL_UNITS_CAP: %.1f > %.1f", slDist / g_unitSize, InpMaxSLUnits));
      return;
   }
   if(InpMaxSLATR > 0.0 && atrVal > 0.0 && slDist > (atrVal * InpMaxSLATR))
   {
      PrintFormat("[FUT SB SKIP] SL %.2fx ATR > MaxSLATR %.2f.", slDist / atrVal, InpMaxSLATR);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("SL_ATR_CAP: %.2f > %.2f", slDist / atrVal, InpMaxSLATR));
      return;
   }

   slPrice = NormalizeDouble((dir > 0) ? (entryPrice - slDist) : (entryPrice + slDist), digits);

   // Unswept Major Opposing Barrier Veto
   string blockPool = "";
   if(FUT_HasBlockingMajorBarrier(dir, entryPrice, slDist, InpMinMajorBarrierRR, pools, blockPool))
   {
      PrintFormat("[FUT SB SKIP] Unswept major opposing pool %s blocks path (< %.2fR).", blockPool, InpMinMajorBarrierRR);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "BARRIER_VETO: " + blockPool);
      return;
   }

   // Spread & Spread-to-SL ratio guard
   double spreadUnits = FUT_GetSpreadInUnits(_Symbol, g_unitSize);
   if(InpMaxSpreadUnits > 0.0 && spreadUnits > InpMaxSpreadUnits)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("SPREAD_TOO_WIDE: %.2f > %.2f", spreadUnits, InpMaxSpreadUnits));
      return;
   }
   double slUnits = slDist / g_unitSize;
   if(InpMaxSpreadToSLPct > 0.0 && slUnits > 0.0 && ((spreadUnits / slUnits) * 100.0) > InpMaxSpreadToSLPct)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("SPREAD_SL_RATIO: %.1f%%", (spreadUnits / slUnits) * 100.0));
      return;
   }

   // Take Profit (Fixed R:R or Unswept Opposing Liquidity Pool + ICT Min Handle Target)
   double tpDist = slDist * InpDefaultRR;
   if(InpTPMode == FUT_TP_OPPOSING_LIQUIDITY)
   {
      double liqTarget = FUT_FindOpposingLiquidityTarget(dir, entryPrice, slDist,
                                                         InpMinLiquidityRR, InpMaxLiquidityRR, pools);
      if(liqTarget > 0.0) tpDist = MathAbs(liqTarget - entryPrice);
   }

   double minTPDist = MathMax(InpMinTargetUnits * g_unitSize, minStop);
   if(tpDist < minTPDist) tpDist = minTPDist;
   double tpPrice = NormalizeDouble((dir > 0) ? (entryPrice + tpDist) : (entryPrice - tpDist), digits);

   double lots = FUT_CalculateLotSize(_Symbol, InpLotMode, InpRiskPercent, InpFixedLots, InpMaxLotSize, slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("LOT_SIZE_ZERO: sl=%.1fu", slUnits));
      return;
   }

   ENUM_ORDER_TYPE mOrder = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!FUT_CheckFreeMargin(mOrder, _Symbol, lots, entryPrice, 0.85))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("MARGIN_INSUFFICIENT: lots=%.2f free=%.2f", lots, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_TryReservePortfolioSlot(InpMagicNumber, _Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      PrintFormat("[FUT SB CAP] %s: %s", pfReason, pfDetail);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), pfReason + ": " + pfDetail);
      return;
   }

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
   BotBridge_ReleasePortfolioSlot(InpMagicNumber, _Symbol, ok);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double fvgUnits = (g_unitSize > 0.0) ? ((setup.fvg.zoneHigh - setup.fvg.zoneLow) / g_unitSize) : 0.0;
      double drPct = (setup.rangeHigh > setup.rangeLow) ? ((fillP - setup.rangeLow) / (setup.rangeHigh - setup.rangeLow) * 100.0) : 50.0;
      PrintFormat("[FUT SB %s OK] %s %.2f %s @ %.2f | SL=%.2f (%.1fu) | TP=%.2f (%.2fR) | Sweep=%s | OB=%d SMT=%d | Ret=%u",
                  (useMarket ? "MKT" : "LIMIT"), (dir > 0 ? "BUY" : "SELL"), lots, _Symbol,
                  fillP, slPrice, slUnits, tpPrice, tpDist / slDist, setup.sweepLabel,
                  (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT, g_trade.ResultRetcode());
      string featJson = StringFormat(
         "{\"strategy_family\":\"ICT_Futures_SilverBullet\",\"entry_exec\":\"%s\",\"sweep\":\"%s\",\"sweep_level\":%.*f,"
         "\"mss_level\":%.*f,\"ob\":%s,\"smt\":%s,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\","
         "\"fvg_units\":%.2f,\"atr_units\":%.2f,\"dealing_range_pct\":%.1f,\"retest_bars\":%d}",
         (useMarket ? "MARKET" : "LIMIT"), BotBridge_JsonEscape(setup.sweepLabel),
         digits, setup.sweepLevel, digits, setup.mssLevel,
         BotBridge_JsonBool(setup.fvg.hasOBConfluence), BotBridge_JsonBool(setup.hasSMT),
         EnumToString(InpSLMode), EnumToString(InpTPMode), fvgUnits,
         (g_unitSize > 0.0 ? atrVal / g_unitSize : 0.0), drPct, (forceMarket ? g_retestBarsWaited : 0));
      BotBridge_LogTradeOpen(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period, tk,
                             (useMarket ? (dir > 0 ? "BUY" : "SELL") : (dir > 0 ? "BUY_LIMIT" : "SELL_LIMIT")),
                             lots, entryPrice, fillP, slPrice, tpPrice, spreadUnits, atrVal,
                             StringFormat("Sweep=%s | OB=%d | SMT=%d | %s",
                                          setup.sweepLabel, (int)setup.fvg.hasOBConfluence,
                                          (int)setup.hasSMT, InpTradeComment),
                             featJson, g_unitSize);
   }
   else
   {
      PrintFormat("[FUT SB ERR] %s %.2f %s @ %.2f | Ret=%u (%s)",
                  (dir > 0 ? "BUY" : "SELL"), lots, _Symbol, entryPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      BotBridge_LogOrderError(InpMagicNumber, "ICT_Futures_SilverBullet_EA", _Symbol, _Period,
                              (dir > 0 ? "BUY" : "SELL"),
                              g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription(), GetLastError(),
                              entryPrice, lots, slPrice, tpPrice, setup.sweepLabel);
   }
}

void UpdateChartHUD()
{
   MqlDateTime ny;
   TimeToStruct(FUT_BrokerToNY(TimeCurrent(), g_tcfg), ny);
   int winId = FUT_GetSilverBulletWindow(ny, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);

   int tradesToday = 0, consecLosses = 0;
   FUT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   string reason = "";
   FUT_IsDailyGuardTriggered(InpMaxDailyLossPct, InpDailyProfitLockPct, dailyPnLPct, reason);

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.22 [%s] | %s %s (Struct=%s, SMT=%s)\n"
      "NY Time: %02d:%02d (%s) | Win: %s | EOD Flat: %02d:%02d\n"
      "News: %s\n"
      "ATR: %.1f u | Spread: %.2f u | Pending: %d | Open: %d\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period),
      EnumToString(InpStructureTF), (StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
      ny.hour, ny.min, (FUT_IsNewYorkDST_UTC(FUT_BrokerToUTC(TimeCurrent(), g_tcfg)) ? "EDT" : "EST"),
      FUT_SilverBulletWindowName(winId), InpFlattenHourNY, InpFlattenMinNY,
      g_news.GetHUDStatus(TimeCurrent()),
      (g_unitSize > 0.0 ? g_lastATR / g_unitSize : 0.0),
      FUT_GetSpreadInUnits(_Symbol, g_unitSize),
      FUT_CountSymbolPendingOrders(_Symbol, InpMagicNumber),
      FUT_CountSymbolPositions(_Symbol, InpMagicNumber),
      tradesToday, InpMaxTradesPerDay, consecLosses, InpMaxConsecLossesDay,
      dailyPnLPct, (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[" + g_haltReason + "]" : "[ACTIVE]"))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
