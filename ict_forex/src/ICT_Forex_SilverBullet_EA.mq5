//+------------------------------------------------------------------+
//|                                    ICT_Forex_SilverBullet_EA.mq5 |
//|        ICT Silver Bullet Automated Trading Model v1.20 (MT5)     |
//|      London (03-04 NY) | NY AM (10-11 NY) | NY PM (14-15 NY)     |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.22"
#property description "Non-repainting ICT Silver Bullet EA v1.20: exact NY DST & 17:00-NY PDH/PDL,"
#property description "MTF swings & EQH/EQL, sweep reclaim, V-reversal MSS, OB+FVG, SMT divergence,"
#property description "unswept DOL & barrier guard, capped retest-close, smart 2-tier news & risk guards."

#include <Trade\Trade.mqh>
#include <ICTForex\ICTForex_Time.mqh>
#include <ICTForex\ICTForex_Structure.mqh>
#include <ICTForex\ICTForex_Risk.mqh>
#include <ICTForex\ICTForex_Visuals.mqh>
#include <ICTForex\ICTForex_NewsFilter.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== Broker Timezone -> America/New_York (Auto US DST) ==="
input int                  InpBrokerBaseGMTOffset   = 0;                       // Broker Winter GMT Offset (Exness = 0, EET = 2)
input ENUM_BROKER_DST_MODE InpBrokerDSTMode         = BROKER_DST_NONE;         // Broker Server DST Mode (Exness = NONE)

input group "=== Silver Bullet 1-Hour NY Windows ==="
input bool                 InpTradeLondonSB         = true;                    // Enable London Open SB (03:00 - 04:00 NY)
input bool                 InpTradeNYAMSB           = true;                    // Enable NY AM SB (10:00 - 11:00 NY)
input bool                 InpTradeNYPMSB           = false;                   // Enable NY PM SB (14:00 - 15:00 NY; hard 15:00 cutoff)
input int                  InpWindowGraceMinutes    = 25;                      // Lon/NYAM Grace Minutes After Window End for Fill
input bool                 InpCancelPendingAfterWin = true;                    // Cancel Unfilled Pending Orders After Window + Grace
input int                  InpMaxTradesPerWindow    = 1;                       // Max Filled Trades Per Silver Bullet Window
input bool                 InpAvoidMonday           = true;                    // ICT Weekly Profile: Skip Monday Accumulation Chop
input bool                 InpAvoidFridayAllDay     = true;                    // ICT Weekly Profile: Skip Friday TGIF Retracement Chop
input bool                 InpAvoidFridayNYPM       = true;                    // Skip Friday NY PM Silver Bullet Window

input group "=== Silver Bullet MTF Liquidity, EQH/EQL, SMT, MSS & FVG ==="
input bool                 InpRequireLiquiditySweep = true;                    // Require Pre/In-Window Liquidity Sweep Before FVG
input int                  InpSweepLookbackBars     = 18;                      // Liquidity Sweep Lookback (Closed LTF Bars)
input double               InpMinSweepPips          = 0.5;                     // Minimum Wick Beyond Liquidity Pool (Pips)
input bool                 InpSweepRequireReclaim   = false;                   // Require Strict Turtle-Soup Reclaim Close (Optional)
input bool                 InpUsePDHL               = true;                    // Track True 17:00-NY Previous Day High/Low (PDH/PDL)
input bool                 InpUseAsianHL            = true;                    // Track Same-Day Asian Session High/Low (20-00 NY)
input bool                 InpUseLondonHL           = true;                    // Track Same-Day London Session High/Low (02-05 NY)
input bool                 InpUseSwingLiquidity     = true;                    // Track Confirmed Structural Swing Highs / Lows
input ENUM_TIMEFRAMES      InpStructureTF           = PERIOD_CURRENT;          // Structural Swing & EQH/EQL Timeframe (0 = Chart TF)
input bool                 InpUseEQHL               = false;                   // Track Relative Equal Highs / Lows (EQH/EQL; Opt-In)
input double               InpEQHLToleranceATR      = 0.20;                    // EQH/EQL Max Price Tolerance (x Structure ATR)
input int                  InpSwingLookbackBars     = 48;                      // Swing Liquidity Lookback (Structure TF Bars)
input int                  InpSwingLeft             = 2;                       // Fractal Swing Left Bars
input int                  InpSwingRight            = 2;                       // Fractal Swing Right Bars
input ENUM_ICT_SMT_MODE    InpSMTMode               = ICT_SMT_LIVE_TAG;        // Cross-Pair SMT Divergence (EURUSD <-> GBPUSD)
input string               InpSMTSymbol             = "";                      // Custom SMT Sibling Symbol (Empty = Auto-Detect)
input bool                 InpRequireMSS            = true;                    // Require Market Structure Shift (MSS) on Break Leg
input int                  InpMSSMaxLookbackBars    = 24;                      // Max Bars Back to Locate Pre-Impulse MSS Swing
input double               InpMinDispBodyATR        = 0.75;                    // Displacement Middle Candle Min Body (x ATR)
input double               InpMinDispBodyRatio      = 0.45;                    // Displacement Candle Min Body / Range Ratio (0-1)
input double               InpMinFVGATR             = 0.20;                    // Minimum FVG Size (x ATR)
input double               InpMinFVGPips            = 1.2;                     // Minimum FVG Size (Pips)
input bool                 InpRequirePremiumDisc    = false;                   // Require Discount (Buy) / Premium (Sell) Entry
input bool                 InpRequireOBConfluence   = false;                   // Require Order Block + FVG Overlap Confluence

input group "=== Optional HTF Directional Bias ==="
input ENUM_ICT_BIAS_MODE   InpBiasMode              = ICT_BIAS_NONE;           // Directional Bias (None / EMA / Midnight / ICT Structure)
input ENUM_TIMEFRAMES      InpBiasHTF               = PERIOD_H1;               // HTF Bias Timeframe (H1 for M5, H4 for M15)
input int                  InpBiasFastEMA           = 20;                      // HTF Bias Fast EMA (only for EMA bias modes)
input int                  InpBiasSlowEMA           = 50;                      // HTF Bias Slow EMA (only for EMA bias modes)
input bool                 InpBiasRequirePriceAlign = false;                   // HTF EMA Mode: Require HTF Close > SlowEMA & Slope Alignment

input group "=== Entry Execution, SL, DOL & Barrier Guard ==="
input ENUM_ICT_ENTRY_STYLE InpEntryStyle            = ICT_ENTRY_RETEST_CLOSE;  // Entry Style (Retest-Close Recommended vs Limit)
input ENUM_ICT_FVG_PRICE   InpFVGEntryPrice         = ICT_FVG_EDGE;            // Limit Mode: FVG Entry Level (Edge / 25% / 50% CE)
input int                  InpRetestExpiryBars      = 10;                      // Retest Mode: Max Bars to Wait for FVG Retest
input double               InpMaxRetestChaseFVG     = 0.0;                     // Retest Mode: Max Close Chase Beyond FVG (x Span, 0=Off)
input double               InpInvalidatePreFillRR   = 1.5;                     // Limit Mode: Cancel if Price Runs X R Pre-Fill (0=Off)
input ENUM_ICT_SL_MODE     InpSLMode                = ICT_SL_SWEEP_EXTREME;    // Stop Loss Structural Placement
input double               InpSLBufferATR           = 0.20;                    // Extra Buffer Beyond Structural SL (x ATR)
input double               InpSLATRMultiple         = 2.0;                     // SL ATR Multiple (only for SL_ATR_MULTIPLE)
input double               InpMinSLPips             = 8.0;                     // Minimum Stop Loss Distance (Pips; skips micro noise)
input double               InpMinSLATR              = 0.0;                     // Minimum Stop Loss Distance (x ATR; 0 = Off)
input double               InpMaxSLPips             = 25.0;                    // Maximum Allowed Stop Loss (Pips; 0 = Off)
input double               InpMaxSLATR              = 4.0;                     // Maximum Allowed Stop Loss (x ATR; 0 = Off)
input ENUM_ICT_TP_MODE     InpTPMode                = ICT_TP_FIXED_RR;         // Take Profit Mode (Fixed R:R or Unswept Opposing Liq)
input double               InpDefaultRR             = 2.2;                     // Default Risk:Reward Multiple
input double               InpMinTargetPips         = 10.0;                    // Silver Bullet Min Draw-on-Liquidity (Pips; ICT 10-15p)
input bool                 InpRequireOpposingDOL    = false;                   // Require Unswept Opposing Liquidity Pool >= MinTargetPips
input double               InpMinMajorBarrierRR     = 0.0;                     // Veto if Unswept Major Pool Blocks < X R (0 = Off)
input double               InpMinLiquidityRR        = 1.8;                     // Min R:R When Targeting Opposing Liquidity
input double               InpMaxLiquidityRR        = 3.5;                     // Max R:R When Targeting Opposing Liquidity

input group "=== Trade Management (Partial TP, BE, Trailing) ==="
input bool                 InpUsePartialTP          = false;                   // Close Partial Volume at Trigger R
input double               InpPartialTriggerR       = 1.2;                     // Partial TP Trigger (R)
input double               InpPartialClosePct       = 50.0;                    // Partial Volume Close (%)
input bool                 InpUseBreakEven          = false;                   // Move SL to Break-Even at Trigger R
input double               InpBETriggerR            = 1.2;                     // Break-Even Trigger Profit (R)
input double               InpBELockR               = 0.10;                    // Break-Even Locked Profit (R)
input bool                 InpUseATRTrail           = false;                   // Enable ATR Trailing Stop
input double               InpTrailStartR           = 1.8;                     // Trailing Activation Profit (R)
input double               InpTrailDistATR          = 1.5;                     // Trailing Distance (x ATR)
input double               InpTrailStepATR          = 0.25;                    // Min Trail Step (x ATR)

input group "=== Economic Calendar High-Impact News Filter ==="
input bool                 InpUseNewsFilter         = true;                    // Enable High-Impact News Blackout Filter
input bool                 InpSmartNewsTiering      = true;                    // Smart 2-Tier Filter (Ignores Oil/Auctions, Tight Tier-2)
input int                  InpNewsMinsBefore        = 30;                      // Tier-1 Blackout Minutes BEFORE News Release
input int                  InpNewsMinsAfter         = 15;                      // Tier-1 Blackout Minutes AFTER News Release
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
input int                  InpMaxGlobalTrades       = 4;                       // Max Simultaneous Active Trades (All EAs, 0 = Off)
input int                  InpMaxTradesPerSymbolAll = 0;                       // Max Active Trades Per Symbol (All EAs, 0 = Off)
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

double          g_pipSize           = 0.0;
double          g_lastATR           = 0.0;
string          g_smtSymbol         = "";
datetime        g_lastBarTime       = 0;
datetime        g_lastHudTime       = 0;
datetime        g_lastSetupFVGTime  = 0;
datetime        g_pendingExpiryTime = 0;
bool            g_dailyHalted       = false;

// Active retest-mode setup tracking
SICT_Setup      g_activeRetest;
int             g_retestBarsWaited  = 0;
int             g_retestWindowKey   = 0;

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

   bool usesHTFEMA    = (InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT);
   bool usesHTFStruct = (InpBiasMode == ICT_BIAS_HTF_STRUCTURE || InpBiasMode == ICT_BIAS_STRUCT_AND_MIDNIGHT);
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

   // Resolve SMT sibling symbol (skip multi-symbol Tester sync in LIVE_TAG mode to save VPS RAM)
   g_smtSymbol = "";
   if(InpSMTMode == ICT_SMT_STRICT_FILTER || (InpSMTMode == ICT_SMT_LIVE_TAG && BotBridge_IsLiveRuntime()))
   {
      g_smtSymbol = ICT_ResolveSMTSymbol(_Symbol, InpSMTSymbol);
      if(StringLen(g_smtSymbol) > 0)
         SymbolSelect(g_smtSymbol, true);
   }

   ZeroMemory(g_activeRetest);
   g_activeRetest.valid = false;
   g_lastBarTime = iTime(_Symbol, _Period, 0);

   g_news.Init(_Symbol, InpUseNewsFilter, InpNewsMinsBefore, InpNewsMinsAfter,
               InpIncludeMediumNews, InpNewsCurrencies, InpSmartNewsTiering);
   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, ICT_GetCurrentSpreadPips(_Symbol, g_pipSize), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                          StringFormat("%s | Entry=%s | Risk=%.2f%% | Win(L=%d,AM=%d,PM=%d)",
                                       InpTradeComment, EnumToString(InpEntryStyle), InpRiskPercent,
                                       (int)InpTradeLondonSB, (int)InpTradeNYAMSB, (int)InpTradeNYPMSB),
                          StringFormat("{\"comment\":\"%s\",\"entry_style\":\"%s\",\"bias_mode\":\"%s\","
                                       "\"structure_tf\":\"%s\",\"risk_pct\":%.2f,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\","
                                       "\"default_rr\":%.2f,\"win_lon\":%s,\"win_nyam\":%s,\"win_nypm\":%s,"
                                       "\"use_partial\":%s,\"use_be\":%s,\"use_trail\":%s,\"news_filter\":%s,"
                                       "\"smt\":\"%s\",\"max_trades_day\":%d,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpEntryStyle),
                                       EnumToString(InpBiasMode), EnumToString(InpStructureTF),
                                       InpRiskPercent, EnumToString(InpSLMode), EnumToString(InpTPMode),
                                       InpDefaultRR, BotBridge_JsonBool(InpTradeLondonSB),
                                       BotBridge_JsonBool(InpTradeNYAMSB), BotBridge_JsonBool(InpTradeNYPMSB),
                                       BotBridge_JsonBool(InpUsePartialTP), BotBridge_JsonBool(InpUseBreakEven),
                                       BotBridge_JsonBool(InpUseATRTrail), BotBridge_JsonBool(InpUseNewsFilter),
                                       BotBridge_JsonEscape(StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
                                       InpMaxTradesPerDay, InpMaxDailyLossPct));

   PrintFormat("[INIT OK] %s v1.20 | %s %s (Struct=%s, EQHL=%d, SMT=%s) | Win(Lon=%d NYAM=%d NYPM=%d) | News=%d(Smart=%d) | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period), EnumToString(InpStructureTF),
               (int)InpUseEQHL, (StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
               (int)InpTradeLondonSB, (int)InpTradeNYAMSB, (int)InpTradeNYPMSB,
               (int)InpUseNewsFilter, (int)InpSmartNewsTiering, InpMagicNumber);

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
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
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

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   if(Bars(_Symbol, _Period) < MathMax(InpSwingLookbackBars, 60))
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

   // 2. Manage open positions (Persistent 1R Partial TP, Break-Even, ATR Trailing)
   ICT_ManageOpenPositions(g_trade, _Symbol, InpMagicNumber,
                           InpUsePartialTP, InpPartialTriggerR, InpPartialClosePct,
                           InpUseBreakEven, InpBETriggerR, InpBELockR,
                           InpUseATRTrail, g_lastATR, InpTrailStartR, InpTrailDistATR, InpTrailStepATR,
                           g_partialDoneTickets);

   // 3. Manage pending limit order invalidation & expiry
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

   // 4. New closed-bar evaluation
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

   // 5. Dashboard Heartbeat (throttled to 15s, no-op in Strategy Tester)
   if(BotBridge_IsLiveRuntime())
   {
      string newsH = g_news.GetHUDStatus(TimeCurrent());
      string st = g_dailyHalted ? "HALTED" : ((StringFind(newsH, "BLACKOUT") == 0) ? "NEWS_BLACKOUT" : "ACTIVE");
      BotBridge_Heartbeat(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                          st, newsH, ICT_GetCurrentSpreadPips(_Symbol, g_pipSize), g_lastATR);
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

      if(InpBiasRequirePriceAlign)
      {
         double htfClose1 = iClose(_Symbol, InpBiasHTF, 1);
         if(htfClose1 <= 0.0) return(99);
         if(htfBias > 0 && (htfClose1 <= s[1] || f[1] < f[2])) return(99);
         if(htfBias < 0 && (htfClose1 >= s[1] || f[1] > f[2])) return(99);
      }
   }
   else if(InpBiasMode == ICT_BIAS_HTF_STRUCTURE || InpBiasMode == ICT_BIAS_STRUCT_AND_MIDNIGHT)
   {
      htfBias = ICT_EvaluateHTFStructureBias(_Symbol, InpBiasHTF);
      if(htfBias == 99) return(99);
   }

   int midBias = 0;
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN ||
      InpBiasMode == ICT_BIAS_HTF_AND_MIDNIGHT ||
      InpBiasMode == ICT_BIAS_STRUCT_AND_MIDNIGHT)
   {
      double midOpen = ICT_GetNYMidnightOpen(_Symbol, _Period, refBrokerTime, g_tcfg);
      double cl1     = iClose(_Symbol, _Period, 1);
      if(midOpen <= 0.0 || cl1 <= 0.0) return(99);
      // ICT Power-of-3: Buy below NY Midnight Open (discount), Sell above NY Midnight Open (premium)
      midBias = (cl1 < midOpen) ? 1 : ((cl1 > midOpen) ? -1 : 99);
   }

   if(InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_STRUCTURE)
      return(htfBias);
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN)
      return(midBias);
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

   int winIdBar1 = ICT_GetSilverBulletWindow(nyBar1, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB);

   // Dashboard Pause Control: keep managing open trades, block new setups & retest entries
   if(BotBridge_IsPaused(InpMagicNumber))
   {
      if(winIdBar1 > 0)
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                                     "PAUSED_BY_DASHBOARD", ICT_SilverBulletWindowName(winIdBar1));
      return;
   }

   // Check active retest-close pending setup first
   if(g_activeRetest.valid)
   {
      ProcessRetestConfirmation(g_lastATR, nyNow);
   }

   // Only search for NEW Silver Bullet FVG setups when closed bar [1] is inside an enabled SB window
   if(winIdBar1 == 0)
      return;

   if(InpAvoidMonday && nyBar1.day_of_week == 1)
      return;
   if(InpAvoidFridayAllDay && nyBar1.day_of_week == 5)
      return;
   if(InpAvoidFridayNYPM && nyBar1.day_of_week == 5 && winIdBar1 == 3)
      return;

   if(ICT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0 ||
      ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
      return;

   if(InpMaxPortfolioPositions > 0 && ICT_CountPortfolioPositions(InpMagicNumber) >= InpMaxPortfolioPositions)
      return;

   // Enforce max trades per Silver Bullet window; hard 15:00 NY cutoff for NY PM window (winId == 3)
   int windowKey = ICT_NYDayKey(nyBar1) * 10 + winIdBar1;
   int graceMins = (winIdBar1 == 3) ? 0 : MathMax(0, InpWindowGraceMinutes);
   datetime approxWinStart = closedBarTime - (datetime)(nyBar1.min * 60 + nyBar1.sec);
   datetime approxWinEnd   = approxWinStart + 3600 + (datetime)(graceMins * 60);

   int filledThisWin = CountFilledTradesInWindow(approxWinStart, approxWinEnd);
   if(filledThisWin >= InpMaxTradesPerWindow)
      return;

   // Daily trade & consecutive loss limits
   int tradesToday = 0, consecLosses = 0;
   ICT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);
   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay)
      return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay)
   {
      BotBridge_LogRiskGuard(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                             "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay),
                             StringFormat("{\"consec_losses\":%d,\"limit\":%d}", consecLosses, InpMaxConsecLossesDay));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                                  "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay));
      return;
   }

   // Account daily loss circuit breaker
   double dailyPnLPct = 0.0;
   if(ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct))
   {
      g_dailyHalted = true;
      PrintFormat("[CIRCUIT BREAKER] Daily P&L %.2f%% <= -%.2f%%. Halting entries.", dailyPnLPct, InpMaxDailyLossPct);
      BotBridge_LogRiskGuard(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f}", dailyPnLPct, InpMaxDailyLossPct));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                                  "DAILY_LOSS_CAP", StringFormat("%.2f%%", dailyPnLPct));
      return;
   }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   string activeNews = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), activeNews))
   {
      PrintFormat("[SB NEWS BLOCK] Skipping new setup during %s.", activeNews);
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                                  "NEWS_BLACKOUT", activeNews);
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_CheckPortfolioCaps(_Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period, pfReason, pfDetail);
      return;
   }

   int biasFilter = EvaluateBias(closedBarTime);
   if(biasFilter == 99)
      return;

   // Collect true NY PDH/PDL, EQH/EQL, same-day session pools & MTF structural swings
   SICT_LiquidityPool pools[];
   ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, false, InpUseAsianHL, InpUseLondonHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools,
                             InpStructureTF, InpUseEQHL, InpEQHLToleranceATR);

   // Scan origin-first [2 -> 1] for an unmitigated displaced FVG
   SICT_Setup setup;
   ZeroMemory(setup);
   setup.valid = false;

   int dirs[2] = {1, -1};
   for(int d = 0; d < 2 && !setup.valid; d++)
   {
      int dir = dirs[d];
      if(biasFilter != 0 && biasFilter != dir)
         continue;

      // 1. Optional Liquidity Sweep prior to / during window
      SICT_SweepEvent sweep;
      ZeroMemory(sweep);
      sweep.valid = false;
      if(InpRequireLiquiditySweep)
      {
         if(!ICT_DetectLiquiditySweep(_Symbol, _Period, pools, InpSweepLookbackBars,
                                      InpMinSweepPips * g_pipSize, InpSweepRequireReclaim, dir, sweep, 2))
            continue;
      }

      // Check cross-pair SMT divergence if configured
      bool hasSMT = false;
      if(sweep.valid && StringLen(g_smtSymbol) > 0 && Bars(g_smtSymbol, _Period) >= 50)
      {
         hasSMT = ICT_CheckSMTDivergence(_Symbol, g_smtSymbol, _Period, dir, sweep);
         if(InpSMTMode == ICT_SMT_STRICT_FILTER && !hasSMT)
            continue;
      }

      // 2. Scan freshly completed displaced FVG at closed bars [1..2]
      for(int fvgBar = 1; fvgBar <= 2; fvgBar++)
      {
         if(sweep.valid && sweep.sweepBarIndex < fvgBar + 1)
            continue;

         SICT_FVG fvg;
         if(!ICT_DetectFVGAtBar(_Symbol, _Period, fvgBar, dir, g_lastATR, g_pipSize,
                                InpMinFVGATR, InpMinFVGPips, InpMinDispBodyATR, InpMinDispBodyRatio, fvg))
            continue;

         if(InpRequireOBConfluence && !fvg.hasOBConfluence)
            continue;

         if(fvg.thirdBarTime == g_lastSetupFVGTime)
            continue;

         // Ensure FVG formed inside (or right at the start of) the active SB window
         MqlDateTime fvgNY;
         TimeToStruct(ICT_BrokerToNY(fvg.thirdBarTime, g_tcfg), fvgNY);
         if(ICT_GetSilverBulletWindow(fvgNY, InpTradeLondonSB, InpTradeNYAMSB, InpTradeNYPMSB) != winIdBar1)
            continue;

         // 3. Optional Market Structure Shift (MSS) confirmation (V- and W-reversal aware)
         double mssLevel = 0.0;
         if(InpRequireMSS)
         {
            if(!ICT_ConfirmMSS(_Symbol, _Period, dir, fvgBar, InpMSSMaxLookbackBars,
                               InpSwingLeft, InpSwingRight, mssLevel,
                               (sweep.valid ? sweep.sweepBarIndex : 0)))
               continue;
         }

         // 4. Compute Dealing Range (sweep extreme / FVG leg origin -> post-MSS impulse extreme)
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
         if(!ICT_CheckDealingRange(dir, plannedEntry, rangeLow, rangeHigh, InpRequirePremiumDisc, false))
            continue;

         // 5. Optional pre-entry check that unswept opposing Draw on Liquidity exists >= MinTargetPips
         if(InpRequireOpposingDOL &&
            !ICT_HasUnsweptOpposingDOL(dir, plannedEntry, InpMinTargetPips * g_pipSize, pools))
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

   if(!setup.valid)
      return;

   g_lastSetupFVGTime = setup.fvg.thirdBarTime;
   ICT_DrawSetupVisuals("SB", setup, approxWinEnd, InpDrawVisuals);

   if(InpEntryStyle == ICT_ENTRY_RETEST_CLOSE)
   {
      g_activeRetest      = setup;
      g_retestBarsWaited  = 0;
      g_retestWindowKey   = windowKey;
      g_pendingExpiryTime = InpCancelPendingAfterWin ? approxWinEnd : 0;
      PrintFormat("[SB SETUP ARMED] %s %s | Win=%s | Sweep=%s | OB=%d SMT=%d | FVG=[%.5f..%.5f]",
                  (setup.direction > 0 ? "BUY" : "SELL"), _Symbol, ICT_SilverBulletWindowName(winIdBar1),
                  setup.sweepLabel, (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT,
                  setup.fvg.zoneLow, setup.fvg.zoneHigh);
      BotBridge_LogEvent("SETUP_ARMED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (setup.direction > 0 ? "BUY" : "SELL"),
                         StringFormat("%s | Sweep=%s | OB=%d | SMT=%d",
                                      ICT_SilverBulletWindowName(winIdBar1), setup.sweepLabel,
                                      (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT),
                         StringFormat("{\"window\":\"%s\",\"sweep\":\"%s\",\"ob\":%s,\"smt\":%s,\"fvg_pips\":%.2f,\"atr_pips\":%.2f}",
                                      ICT_SilverBulletWindowName(winIdBar1), setup.sweepLabel,
                                      (setup.fvg.hasOBConfluence ? "true" : "false"),
                                      (setup.hasSMT ? "true" : "false"),
                                      (g_pipSize > 0.0 ? (setup.fvg.zoneHigh - setup.fvg.zoneLow) / g_pipSize : 0.0),
                                      (g_pipSize > 0.0 ? g_lastATR / g_pipSize : 0.0)));
      return;
   }

   datetime expiryTime = InpCancelPendingAfterWin ? approxWinEnd : 0;
   SubmitSilverBulletOrder(setup, pools, g_lastATR, expiryTime, false);
}

//+------------------------------------------------------------------+
//| Process Capped Retest-Close Confirmation Mode                    |
//+------------------------------------------------------------------+
void ProcessRetestConfirmation(const double atrVal, const MqlDateTime &nyNow)
{
   g_retestBarsWaited++;

   // Hard 15:00 NY cutoff for NY PM SB setups + standard expiry check
   int curNYMins = ICT_NYMinutesOfDay(nyNow);
   bool nypmPastCutoff = ((g_retestWindowKey % 10) == 3 && curNYMins >= (15 * 60));

   if(nypmPastCutoff || g_retestBarsWaited > InpRetestExpiryBars ||
      (g_pendingExpiryTime > 0 && TimeCurrent() >= g_pendingExpiryTime))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (g_activeRetest.direction > 0 ? "BUY" : "SELL"), "RETEST_EXPIRED");
      g_activeRetest.valid = false;
      return;
   }

   if(ICT_CountSymbolPositions(_Symbol, InpMagicNumber) > 0)
   {
      g_activeRetest.valid = false;
      return;
   }

   double o1 = iOpen(_Symbol,  _Period, 1);
   double h1 = iHigh(_Symbol,  _Period, 1);
   double l1 = iLow(_Symbol,   _Period, 1);
   double c1 = iClose(_Symbol, _Period, 1);

   int dir = g_activeRetest.direction;
   if(dir > 0 && h1 > g_activeRetest.rangeHigh) g_activeRetest.rangeHigh = h1;
   if(dir < 0 && l1 < g_activeRetest.rangeLow)  g_activeRetest.rangeLow  = l1;

   // Invalidate if closed completely through the far side of the FVG or breached sweep extreme
   if((dir > 0 && (c1 < g_activeRetest.fvg.zoneLow  || l1 < g_activeRetest.sweepExtreme)) ||
      (dir < 0 && (c1 > g_activeRetest.fvg.zoneHigh || h1 > g_activeRetest.sweepExtreme)))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "FVG_OR_SWEEP_INVALIDATED");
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

   // Anti-Chase Guard: allow strong momentum rejections (<= 1.5x FVG / 1.0x ATR), reject extreme runaway chases (> 1.45x ATR)
   double fvgSpan   = MathMax(g_activeRetest.fvg.zoneHigh - g_activeRetest.fvg.zoneLow,
                              SymbolInfoDouble(_Symbol, SYMBOL_POINT));
   double chaseDist = (dir > 0) ? (c1 - g_activeRetest.fvg.zoneHigh)
                                : (g_activeRetest.fvg.zoneLow - c1);
   double maxChase  = MathMin(MathMax(fvgSpan * InpMaxRetestChaseFVG, atrVal * 1.00), atrVal * 1.45);
   if(InpMaxRetestChaseFVG > 0.0 && chaseDist > maxChase)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("RETEST_CHASE_BLOCKED: %.1fp > %.1fp", chaseDist / g_pipSize, maxChase / g_pipSize),
                         StringFormat("{\"chase_pips\":%.2f,\"max_chase_pips\":%.2f,\"bars_waited\":%d}",
                                      chaseDist / g_pipSize, maxChase / g_pipSize, g_retestBarsWaited));
      return;
   }

   if(!ICT_CheckRetestDealingRange(dir, c1, g_activeRetest.rangeLow, g_activeRetest.rangeHigh,
                                   InpRequirePremiumDisc))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "RETEST_DEALING_RANGE",
                         StringFormat("{\"close\":%.5f,\"range_low\":%.5f,\"range_high\":%.5f,\"bars_waited\":%d}",
                                      c1, g_activeRetest.rangeLow, g_activeRetest.rangeHigh, g_retestBarsWaited));
      return;
   }

   string newsEv = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
   {
      PrintFormat("[SB NEWS BLOCK] Retest skipped during %s.", newsEv);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "RETEST_NEWS_BLOCKED: " + newsEv);
      if(InpCancelPendingOnNews) g_activeRetest.valid = false;
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_CheckPortfolioCaps(_Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), pfReason + ": " + pfDetail);
      g_activeRetest.valid = false;
      return;
   }

   SICT_LiquidityPool pools[];
   ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, false, InpUseAsianHL, InpUseLondonHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools,
                             InpStructureTF, InpUseEQHL, InpEQHLToleranceATR);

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

   return((fvg.direction > 0) ? fvg.zoneHigh : fvg.zoneLow);
}

//+------------------------------------------------------------------+
//| Compute SL, TP, Barrier/Spread Guard, Lot Size & Submit Order    |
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
            entryPrice = desiredEntry;
         else if(ask > setup.fvg.zoneLow && ask <= setup.fvg.zoneHigh + atrVal * 0.15)
         {
            useMarket  = true;
            entryPrice = ask;
         }
         else
            return;
      }
      else
      {
         if(desiredEntry >= bid + minStop)
            entryPrice = desiredEntry;
         else if(bid < setup.fvg.zoneHigh && bid >= setup.fvg.zoneLow - atrVal * 0.15)
         {
            useMarket  = true;
            entryPrice = bid;
         }
         else
            return;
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
   if(InpMinSLATR > 0.0 && atrVal > 0.0)
      minSLDist = MathMax(minSLDist, atrVal * InpMinSLATR);
   // Skip micro-noise setups (< 70% of MinSL) instead of inflating SL & TP artificially
   if(slDist < minSLDist * 0.70)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_MICRO_NOISE: %.1fp < %.1fp", slDist / g_pipSize, (minSLDist * 0.70) / g_pipSize));
      return;
   }
   if(slDist < minSLDist) slDist = minSLDist;

   if(InpMaxSLPips > 0.0 && slDist > (InpMaxSLPips * g_pipSize))
   {
      PrintFormat("[SB SKIP] Structural SL %.1f pips exceeds InpMaxSLPips %.1f.", slDist / g_pipSize, InpMaxSLPips);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_TOO_WIDE: %.1fp > %.1fp", slDist / g_pipSize, InpMaxSLPips));
      return;
   }
   if(InpMaxSLATR > 0.0 && atrVal > 0.0 && slDist > (atrVal * InpMaxSLATR))
   {
      PrintFormat("[SB SKIP] Structural SL %.2fx ATR exceeds InpMaxSLATR %.2f.", slDist / atrVal, InpMaxSLATR);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_ATR_CAP: %.2f > %.2f", slDist / atrVal, InpMaxSLATR));
      return;
   }

   slPrice = NormalizeDouble((dir > 0) ? (entryPrice - slDist) : (entryPrice + slDist), digits);

   // 2. Unswept Major Opposing Barrier Veto
   string blockPool = "";
   if(ICT_HasBlockingMajorBarrier(dir, entryPrice, slDist, InpMinMajorBarrierRR, pools, blockPool))
   {
      PrintFormat("[SB SKIP] Unswept major opposing pool %s blocks path (< %.2fR).", blockPool, InpMinMajorBarrierRR);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "BARRIER_VETO: " + blockPool);
      return;
   }

   // 3. Spread & Spread-to-SL Guards
   double spreadPips = ICT_GetCurrentSpreadPips(_Symbol, g_pipSize);
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SPREAD_TOO_WIDE: %.2fp > %.2fp", spreadPips, InpMaxSpreadPips));
      return;
   }

   double slPips = slDist / g_pipSize;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0 && ((spreadPips / slPips) * 100.0) > InpMaxSpreadToSLPct)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SPREAD_SL_RATIO: %.1f%% > %.1f%%", (spreadPips / slPips) * 100.0, InpMaxSpreadToSLPct));
      return;
   }

   // 4. Take Profit Calculation (Fixed R:R or Unswept Opposing Liquidity Pool + SB Min Target Pips)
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

   // 5. Lot Sizing & Margin Check
   double lots = ICT_CalculateLotSize(_Symbol, InpLotMode, InpRiskPercent, InpFixedLots, InpMaxLotSize, slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("LOT_SIZE_ZERO: sl=%.1fp", slPips));
      return;
   }

   ENUM_ORDER_TYPE marginOrderType = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!ICT_CheckFreeMargin(marginOrderType, _Symbol, lots, entryPrice, 0.85))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("MARGIN_INSUFFICIENT: lots=%.2f free=%.2f", lots, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
   }

   // 6. Atomic Portfolio & Per-Symbol Slot Reservation + Submit Order
   string pfReason = "", pfDetail = "";
   if(!BotBridge_TryReservePortfolioSlot(InpMagicNumber, _Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      PrintFormat("[SB CAP] %s: %s", pfReason, pfDetail);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), pfReason + ": " + pfDetail);
      return;
   }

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
   BotBridge_ReleasePortfolioSlot(InpMagicNumber, _Symbol, ok);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double fvgPips = (g_pipSize > 0.0) ? ((setup.fvg.zoneHigh - setup.fvg.zoneLow) / g_pipSize) : 0.0;
      double drPct = (setup.rangeHigh > setup.rangeLow) ? ((fillP - setup.rangeLow) / (setup.rangeHigh - setup.rangeLow) * 100.0) : 50.0;
      PrintFormat("[SB %s OK] %s %.2f %s @ %.5f | SL=%.5f (%.1fp) | TP=%.5f (%.2fR) | Sweep=%s | OB=%d SMT=%d | Ret=%u",
                  (useMarket ? "MKT" : "LIMIT"), (dir > 0 ? "BUY" : "SELL"), lots, _Symbol,
                  fillP, slPrice, slPips, tpPrice, tpDist / slDist, setup.sweepLabel,
                  (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT, g_trade.ResultRetcode());
      string featJson = StringFormat(
         "{\"strategy_family\":\"ICT_SilverBullet\",\"entry_exec\":\"%s\",\"sweep\":\"%s\",\"sweep_level\":%.*f,"
         "\"mss_level\":%.*f,\"ob\":%s,\"smt\":%s,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\","
         "\"fvg_pips\":%.2f,\"atr_pips\":%.2f,\"dealing_range_pct\":%.1f,\"retest_bars\":%d}",
         (useMarket ? "MARKET" : "LIMIT"), BotBridge_JsonEscape(setup.sweepLabel),
         digits, setup.sweepLevel, digits, setup.mssLevel,
         BotBridge_JsonBool(setup.fvg.hasOBConfluence), BotBridge_JsonBool(setup.hasSMT),
         EnumToString(InpSLMode), EnumToString(InpTPMode), fvgPips,
         (g_pipSize > 0.0 ? atrVal / g_pipSize : 0.0), drPct, (forceMarket ? g_retestBarsWaited : 0));
      BotBridge_LogTradeOpen(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period, tk,
                             (useMarket ? (dir > 0 ? "BUY" : "SELL") : (dir > 0 ? "BUY_LIMIT" : "SELL_LIMIT")),
                             lots, entryPrice, fillP, slPrice, tpPrice, spreadPips, atrVal,
                             StringFormat("Sweep=%s | OB=%d | SMT=%d | %s",
                                          setup.sweepLabel, (int)setup.fvg.hasOBConfluence,
                                          (int)setup.hasSMT, InpTradeComment),
                             featJson, g_pipSize);
   }
   else
   {
      PrintFormat("[SB ORDER ERR] %s %.2f %s @ %.5f | Ret=%u (%s)",
                  (dir > 0 ? "BUY" : "SELL"), lots, _Symbol, entryPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      BotBridge_LogOrderError(InpMagicNumber, "ICT_Forex_SilverBullet_EA", _Symbol, _Period,
                              (dir > 0 ? "BUY" : "SELL"),
                              g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription(), GetLastError(),
                              entryPrice, lots, slPrice, tpPrice, setup.sweepLabel);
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
      "%s v1.22 [%s] | %s %s (Struct=%s, SMT=%s)\n"
      "NY Time: %02d:%02d (%s) | Window: %s\n"
      "News: %s\n"
      "ATR: %.1f pips | Spread: %.1f pips | Pending: %d | Open: %d\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period),
      EnumToString(InpStructureTF), (StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
      ny.hour, ny.min, (ICT_IsNewYorkDST_UTC(ICT_BrokerToUTC(TimeCurrent(), g_tcfg)) ? "EDT" : "EST"),
      ICT_SilverBulletWindowName(winId),
      g_news.GetHUDStatus(TimeCurrent()),
      (g_pipSize > 0.0 ? g_lastATR / g_pipSize : 0.0),
      ICT_GetCurrentSpreadPips(_Symbol, g_pipSize),
      ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber),
      ICT_CountSymbolPositions(_Symbol, InpMagicNumber),
      tradesToday, InpMaxTradesPerDay, consecLosses, InpMaxConsecLossesDay,
      dailyPnLPct, (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[HALTED]" : "[ACTIVE]"))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
