//+------------------------------------------------------------------+
//|                                            ICT_Forex_2022_EA.mq5 |
//|     ICT 2022 Mentorship Model Automated Trading EA v1.20 (MT5)   |
//|  HTF Structure/Bias + Sweep -> V/W MSS -> P/D OB+FVG -> Unswept  |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.22"
#property description "Non-repainting ICT 2022 Mentorship Model EA v1.20: ICT HTF Structure/Midnight"
#property description "bias, Killzone & Macro filtering, 17:00-NY PDH/PDL, MTF EQH/EQL & Swings,"
#property description "SMT divergence, OB+FVG P/D entries, unswept DOL/barrier guard & smart 2-tier news."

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

input group "=== ICT Killzones & Macros (America/New_York Local Time) ==="
input bool                 InpUseKillzones          = true;                    // Restrict New Setups to Active ICT Killzones
input bool                 InpUseICTMacroFilter     = false;                   // Also Restrict Setups to ICT Macro Windows
input bool                 InpTradeLondonKZ         = true;                    // Enable London Killzone (02:00 - 05:00 NY)
input int                  InpLondonStartHourNY     = 2;                       // London KZ Start Hour (NY)
input int                  InpLondonEndHourNY       = 5;                       // London KZ End Hour (NY)
input bool                 InpTradeNYAMKZ           = true;                    // Enable NY AM Killzone (07:00 - 11:00 NY)
input int                  InpNYAMStartHourNY       = 7;                       // NY AM KZ Start Hour (NY)
input int                  InpNYAMEndHourNY         = 11;                      // NY AM KZ End Hour (NY)
input bool                 InpTradeNYPMKZ           = false;                   // Enable NY PM Killzone (13:30 - 16:00 NY)
input bool                 InpCancelOutsideKZ       = true;                    // Cancel Unfilled Pending / Retest When KZ Ends
input bool                 InpAvoidMonday           = true;                    // ICT Weekly Profile: Skip Monday Accumulation Chop
input bool                 InpAvoidFridayAllDay     = true;                    // ICT Weekly Profile: Skip Friday TGIF Retracement Chop
input bool                 InpAvoidFridayLate       = true;                    // Block New Entries After Friday Cutoff (NY)
input int                  InpFridayCutoffHourNY    = 12;                      // Friday Cutoff Hour (NY Time, 12 = Noon NY)

input group "=== Step 1: Higher-Timeframe Directional Bias ==="
input ENUM_ICT_BIAS_MODE   InpBiasMode              = ICT_BIAS_HTF_EMA;        // Directional Bias Mode (H1 EMA / ICT Structure / Midnight)
input ENUM_TIMEFRAMES      InpBiasHTF               = PERIOD_H1;               // HTF Bias Timeframe (H1 for M5, H4 for M15)
input int                  InpBiasFastEMA           = 20;                      // HTF Fast EMA Period (for EMA bias modes)
input int                  InpBiasSlowEMA           = 50;                      // HTF Slow EMA Period (for EMA bias modes)
input bool                 InpBiasRequireTrend200   = false;                   // HTF EMA Mode: Also Require 200 EMA Alignment
input bool                 InpBiasRequirePriceAlign = false;                   // HTF EMA Mode: Require HTF Close > SlowEMA & Slope Alignment

input group "=== Step 2: MTF Liquidity Pools, EQH/EQL, SMT & Sweep ==="
input int                  InpSweepLookbackBars     = 20;                      // Max Closed LTF Bars Back for Liquidity Sweep
input double               InpMinSweepPips          = 0.5;                     // Min Sweep Penetration Beyond Pool (Pips)
input bool                 InpSweepRequireReclaim   = false;                   // Require Strict Turtle-Soup Reclaim Close (Optional)
input bool                 InpUsePDHL               = true;                    // Liquidity: True 17:00-NY Previous Day High/Low
input bool                 InpUsePWHL               = true;                    // Liquidity: Previous Week High / Low (PWH/PWL)
input bool                 InpUseAsianHL            = true;                    // Liquidity: Same-Day Asian Session High/Low (20-00 NY)
input bool                 InpUseLondonHL           = true;                    // Liquidity: Same-Day London Session High/Low (02-05 NY)
input bool                 InpUseSwingLiquidity     = true;                    // Liquidity: Confirmed Structural Swing Highs / Lows
input ENUM_TIMEFRAMES      InpStructureTF           = PERIOD_CURRENT;          // Structural Swing & EQH/EQL Timeframe (0 = Chart TF)
input bool                 InpUseEQHL               = false;                   // Liquidity: Relative Equal Highs / Lows (EQH/EQL; Opt-In)
input double               InpEQHLToleranceATR      = 0.20;                    // EQH/EQL Max Price Tolerance (x Structure ATR)
input int                  InpSwingLookbackBars     = 60;                      // Swing Liquidity Lookback (Structure TF Bars)
input int                  InpSwingLeft             = 2;                       // Fractal Swing Left Bars
input int                  InpSwingRight            = 2;                       // Fractal Swing Right Bars
input ENUM_ICT_SMT_MODE    InpSMTMode               = ICT_SMT_LIVE_TAG;        // Cross-Pair SMT Divergence (EURUSD <-> GBPUSD)
input string               InpSMTSymbol             = "";                      // Custom SMT Sibling Symbol (Empty = Auto-Detect)

input group "=== Step 3: Displacement + MSS + FVG + Premium/Discount ==="
input int                  InpMSSMaxLookbackBars    = 28;                      // Max Bars Back to Locate Pre-Impulse MSS Swing
input double               InpMinDispBodyATR        = 0.85;                    // Displacement Middle Candle Min Body (x ATR)
input double               InpMinDispBodyRatio      = 0.50;                    // Displacement Candle Min Body / Range Ratio
input double               InpMinFVGATR             = 0.25;                    // Minimum FVG Size (x ATR)
input double               InpMinFVGPips            = 1.5;                     // Minimum FVG Size (Pips)
input bool                 InpRequirePremiumDisc    = true;                    // Enforce Discount (<50% Buy) / Premium (>50% Sell)
input bool                 InpRequireOTE            = false;                   // Strict OTE Confluence (0.618 - 0.786 Fib Zone)
input bool                 InpRequireOBConfluence   = false;                   // Require Order Block + FVG Overlap Confluence

input group "=== Step 4: Entry Execution, SL, Barrier Guard & Liquidity TP ==="
input ENUM_ICT_ENTRY_STYLE InpEntryStyle            = ICT_ENTRY_RETEST_CLOSE;  // Entry Style (Retest-Close Recommended vs Limit)
input ENUM_ICT_FVG_PRICE   InpFVGEntryPrice         = ICT_FVG_EDGE_25;         // Limit Mode: FVG Entry Price (Edge / 25% / 50% CE)
input int                  InpPendingExpiryBars     = 12;                      // Expire Unfilled Limit / Retest After N Bars
input double               InpMaxRetestChaseFVG     = 1.50;                    // Retest Mode: Max Close Chase Beyond FVG (x Span, 0=Off)
input double               InpInvalidatePreFillRR   = 1.5;                     // Limit Mode: Cancel if Price Runs X R Pre-Fill
input ENUM_ICT_SL_MODE     InpSLMode                = ICT_SL_SWEEP_EXTREME;    // Stop Loss Placement (Sweep Extreme / FVG C1 / ATR)
input double               InpSLBufferATR           = 0.25;                    // Extra Buffer Beyond Structural SL (x ATR)
input double               InpSLATRMultiple         = 2.0;                     // SL ATR Multiple (for SL_ATR_MULTIPLE mode)
input double               InpMinSLPips             = 8.0;                     // Minimum Stop Loss Distance (Pips; skips micro noise)
input double               InpMinSLATR              = 0.0;                     // Minimum Stop Loss Distance (x ATR; 0 = Off)
input double               InpMaxSLPips             = 25.0;                    // Maximum Allowed Stop Loss (Pips; 0 = Off)
input double               InpMaxSLATR              = 4.0;                     // Maximum Allowed Stop Loss (x ATR; 0 = Off)
input ENUM_ICT_TP_MODE     InpTPMode                = ICT_TP_OPPOSING_LIQUIDITY; // Take Profit Mode (Unswept Opposing Liq)
input double               InpDefaultRR             = 2.5;                     // Fallback / Fixed Risk:Reward Multiple
input double               InpMinMajorBarrierRR     = 0.0;                     // Veto if Unswept Major Pool Blocks < X R (0 = Off)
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
input double               InpMaxSpreadPips         = 2.2;                     // Max Spread (Pips, 0 = Off)
input double               InpMaxSpreadToSLPct      = 15.0;                    // Max Spread as % of SL Distance (0 = Off)
input int                  InpCooldownBars          = 6;                       // Min LTF Bars Between Entries on This Symbol
input int                  InpMaxTradesPerDay       = 2;                       // Max Entries Per Day on This Symbol
input int                  InpMaxConsecLossesDay    = 2;                       // Pause Symbol After N Consecutive Losses Today
input int                  InpMaxPortfolioPositions = 3;                       // Max Simultaneous Open Positions (This Magic)
input int                  InpMaxGlobalTrades       = 4;                       // Max Simultaneous Active Trades (All EAs, 0 = Off)
input int                  InpMaxTradesPerSymbolAll = 0;                       // Max Active Trades Per Symbol (All EAs, 0 = Off)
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
string          g_smtSymbol         = "";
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

   if(!InpUsePDHL && !InpUsePWHL && !InpUseAsianHL && !InpUseLondonHL && !InpUseSwingLiquidity && !InpUseEQHL)
   {
      Print("[CONFIG ERROR] ICT 2022 Model requires at least one liquidity pool enabled.");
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
      if(InpBiasRequireTrend200)
         g_hBiasTrend = iMA(_Symbol, InpBiasHTF, 200, 0, MODE_EMA, PRICE_CLOSE);

      if(g_hBiasFast == INVALID_HANDLE || g_hBiasSlow == INVALID_HANDLE ||
         (InpBiasRequireTrend200 && g_hBiasTrend == INVALID_HANDLE))
      {
         ReleaseHandles();
         return(INIT_FAILED);
      }
   }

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
   BotBridge_Heartbeat(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, ICT_GetCurrentSpreadPips(_Symbol, g_pipSize), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                          StringFormat("%s | Bias=%s | Entry=%s | Risk=%.2f%%",
                                       InpTradeComment, EnumToString(InpBiasMode), EnumToString(InpEntryStyle), InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"entry_style\":\"%s\",\"bias_mode\":\"%s\",\"bias_htf\":\"%s\","
                                       "\"structure_tf\":\"%s\",\"risk_pct\":%.2f,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\","
                                       "\"default_rr\":%.2f,\"use_partial\":%s,\"use_be\":%s,\"use_trail\":%s,"
                                       "\"news_filter\":%s,\"smt\":\"%s\",\"max_trades_day\":%d,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpEntryStyle),
                                       EnumToString(InpBiasMode), EnumToString(InpBiasHTF), EnumToString(InpStructureTF),
                                       InpRiskPercent, EnumToString(InpSLMode), EnumToString(InpTPMode),
                                       InpDefaultRR, BotBridge_JsonBool(InpUsePartialTP), BotBridge_JsonBool(InpUseBreakEven),
                                       BotBridge_JsonBool(InpUseATRTrail), BotBridge_JsonBool(InpUseNewsFilter),
                                       BotBridge_JsonEscape(StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
                                       InpMaxTradesPerDay, InpMaxDailyLossPct));

   PrintFormat("[INIT OK] %s v1.20 | %s %s (Struct=%s, SMT=%s) | Bias=%s(%s) | KZ=%d(Macro=%d) | PD=%d OTE=%d | News=%d(Smart=%d) | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period), EnumToString(InpStructureTF),
               (StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
               EnumToString(InpBiasMode), EnumToString(InpBiasHTF),
               (int)InpUseKillzones, (int)InpUseICTMacroFilter,
               (int)InpRequirePremiumDisc, (int)InpRequireOTE,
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
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                          StringFormat("%s stopped: %s", InpTradeComment, BotBridge_DeinitReasonText(reason)),
                          StringFormat("{\"deinit_reason\":%d}", reason));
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

   // 2. Manage open positions (Persistent 1R Partial TP, Break-Even, ATR Trailing)
   ICT_ManageOpenPositions(g_trade, _Symbol, InpMagicNumber,
                           InpUsePartialTP, InpPartialTriggerR, InpPartialClosePct,
                           InpUseBreakEven, InpBETriggerR, InpBELockR,
                           InpUseATRTrail, g_lastATR, InpTrailStartR, InpTrailDistATR, InpTrailStepATR,
                           g_partialDoneTickets);

   // 3. Manage pending limit order invalidation, expiry, and KZ-end cancellation
   if(ICT_CountSymbolPendingOrders(_Symbol, InpMagicNumber) > 0)
   {
      if(InpCancelOutsideKZ && InpUseKillzones)
      {
         MqlDateTime nyCur;
         TimeToStruct(ICT_BrokerToNY(TimeCurrent(), g_tcfg), nyCur);
         if(GetActiveKillzone(nyCur) == 0)
            ICT_CancelAllPendingOrders(g_trade, _Symbol, InpMagicNumber, "Killzone ended");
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
      ICT_ManagePendingOrderInvalidation(g_trade, _Symbol, InpMagicNumber,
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
      BotBridge_Heartbeat(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                          st, newsH, ICT_GetCurrentSpreadPips(_Symbol, g_pipSize), g_lastATR);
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
//| Step 1: Evaluate HTF Structure / EMA / Midnight Directional Bias |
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

      if(InpBiasRequirePriceAlign)
      {
         double htfClose1 = iClose(_Symbol, InpBiasHTF, 1);
         if(htfClose1 <= 0.0) return(99);
         if(htfBias > 0 && (htfClose1 <= s[1] || f[1] < f[2])) return(99);
         if(htfBias < 0 && (htfClose1 >= s[1] || f[1] > f[2])) return(99);
      }

      if(InpBiasRequireTrend200)
      {
         double tr[];
         ArraySetAsSeries(tr, true);
         if(CopyBuffer(g_hBiasTrend, 0, 0, 3, tr) < 3) return(99);
         if(htfBias > 0 && s[1] <= tr[1]) return(99);
         if(htfBias < 0 && s[1] >= tr[1]) return(99);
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
      midBias = (cl1 < midOpen) ? 1 : ((cl1 > midOpen) ? -1 : 99);
   }

   if(InpBiasMode == ICT_BIAS_HTF_EMA || InpBiasMode == ICT_BIAS_HTF_STRUCTURE)
      return(htfBias);
   if(InpBiasMode == ICT_BIAS_MIDNIGHT_OPEN)
      return(midBias);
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

   int kzId = GetActiveKillzone(nyBar1);

   // Process active retest setup first (enforcing KZ cutoff when InpCancelOutsideKZ=true)
   if(g_activeRetest.valid)
      ProcessRetestConfirmation(g_lastATR, kzId);

   // 1. Killzone, Optional ICT Macro & Friday cutoff check
   if(InpUseKillzones && kzId == 0)
      return;
   if(InpUseICTMacroFilter && !ICT_IsInMacroWindow(nyBar1))
      return;
   if(InpAvoidMonday && nyBar1.day_of_week == 1)
      return;
   if(InpAvoidFridayAllDay && nyBar1.day_of_week == 5)
      return;
   if(InpAvoidFridayLate && nyBar1.day_of_week == 5 && nyBar1.hour >= InpFridayCutoffHourNY)
      return;

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                                  "PAUSED_BY_DASHBOARD", ICT_KillzoneName(kzId));
      return;
   }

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
   {
      BotBridge_LogRiskGuard(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                             "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay),
                             StringFormat("{\"consec_losses\":%d,\"limit\":%d}", consecLosses, InpMaxConsecLossesDay));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                                  "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay));
      return;
   }

   double dailyPnLPct = 0.0;
   if(ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct))
   {
      g_dailyHalted = true;
      PrintFormat("[CIRCUIT BREAKER] Daily P&L %.2f%% <= -%.2f%%. Halting entries.", dailyPnLPct, InpMaxDailyLossPct);
      BotBridge_LogRiskGuard(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f}", dailyPnLPct, InpMaxDailyLossPct));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                                  "DAILY_LOSS_CAP", StringFormat("%.2f%%", dailyPnLPct));
      return;
   }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   string activeNews = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), activeNews))
   {
      PrintFormat("[ICT22 NEWS BLOCK] Skipping new setup during %s.", activeNews);
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                                  "NEWS_BLACKOUT", activeNews);
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_CheckPortfolioCaps(_Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period, pfReason, pfDetail);
      return;
   }

   // 5. Evaluate HTF / Midnight bias
   int bias = EvaluateBias2022(closedBarTime);
   if(bias == 99)
      return;

   // 6. Collect all enabled MTF/Session/Daily liquidity pools
   SICT_LiquidityPool pools[];
   int poolCount = ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                                             InpUsePDHL, InpUsePWHL, InpUseAsianHL, InpUseLondonHL,
                                             InpUseSwingLiquidity, InpSwingLookbackBars,
                                             InpSwingLeft, InpSwingRight, pools,
                                             InpStructureTF, InpUseEQHL, InpEQHLToleranceATR);
   if(poolCount == 0)
      return;

   // 7. Full ICT 2022 Sequence: Sweep -> Origin/OB FVG + V/W MSS -> Discount/Premium/OTE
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
                                   InpMinSweepPips * g_pipSize, InpSweepRequireReclaim, dir, sweep, 2))
         continue;

      bool hasSMT = false;
      if(StringLen(g_smtSymbol) > 0 && Bars(g_smtSymbol, _Period) >= 50)
      {
         hasSMT = ICT_CheckSMTDivergence(_Symbol, g_smtSymbol, _Period, dir, sweep);
         if(InpSMTMode == ICT_SMT_STRICT_FILTER && !hasSMT)
            continue;
      }

      // Step 3: Freshly completed displaced FVG at closed bars [1..2]
      for(int fvgBar = 1; fvgBar <= 2; fvgBar++)
      {
         if(sweep.sweepBarIndex < fvgBar + 1)
            continue;

         SICT_FVG fvg;
         if(!ICT_DetectFVGAtBar(_Symbol, _Period, fvgBar, dir, g_lastATR, g_pipSize,
                                InpMinFVGATR, InpMinFVGPips, InpMinDispBodyATR, InpMinDispBodyRatio, fvg))
            continue;

         if(InpRequireOBConfluence && !fvg.hasOBConfluence)
            continue;

         if(fvg.thirdBarTime == g_lastSetupFVGTime)
            continue;

         double mssLevel = 0.0;
         if(!ICT_ConfirmMSS(_Symbol, _Period, dir, fvgBar, InpMSSMaxLookbackBars,
                            InpSwingLeft, InpSwingRight, mssLevel, sweep.sweepBarIndex))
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
         if(!ICT_CheckDealingRange(dir, plannedEntry, rangeLow, rangeHigh, InpRequirePremiumDisc, InpRequireOTE))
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
         setup.hasSMT       = hasSMT;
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
      PrintFormat("[ICT22 ARMED] %s %s | KZ=%s | Sweep=%s(%.5f) | MSS=%.5f | OB=%d SMT=%d | FVG=[%.5f..%.5f]",
                  (setup.direction > 0 ? "BUY" : "SELL"), _Symbol, ICT_KillzoneName(kzId),
                  setup.sweepLabel, setup.sweepLevel, setup.mssLevel,
                  (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT,
                  setup.fvg.zoneLow, setup.fvg.zoneHigh);
      BotBridge_LogEvent("SETUP_ARMED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (setup.direction > 0 ? "BUY" : "SELL"),
                         StringFormat("%s | Sweep=%s | OB=%d | SMT=%d",
                                      ICT_KillzoneName(kzId), setup.sweepLabel,
                                      (int)setup.fvg.hasOBConfluence, (int)setup.hasSMT),
                         StringFormat("{\"kz\":\"%s\",\"sweep\":\"%s\",\"ob\":%s,\"smt\":%s,\"fvg_pips\":%.2f,\"atr_pips\":%.2f}",
                                      ICT_KillzoneName(kzId), setup.sweepLabel,
                                      (setup.fvg.hasOBConfluence ? "true" : "false"),
                                      (setup.hasSMT ? "true" : "false"),
                                      (g_pipSize > 0.0 ? (setup.fvg.zoneHigh - setup.fvg.zoneLow) / g_pipSize : 0.0),
                                      (g_pipSize > 0.0 ? g_lastATR / g_pipSize : 0.0)));
      return;
   }

   Submit2022Order(setup, pools, g_lastATR, expiryTime, false);
}

//+------------------------------------------------------------------+
//| Process Confirmed Capped Retest-Close Entry                      |
//+------------------------------------------------------------------+
void ProcessRetestConfirmation(const double atrVal, const int currentKZId)
{
   if(BotBridge_IsPaused(InpMagicNumber))
      return;

   if(InpCancelOutsideKZ && InpUseKillzones && currentKZId == 0)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (g_activeRetest.direction > 0 ? "BUY" : "SELL"), "KILLZONE_ENDED");
      g_activeRetest.valid = false;
      return;
   }

   g_retestBarsWaited++;
   if(g_retestBarsWaited > InpPendingExpiryBars ||
      (g_pendingExpiryTime > 0 && TimeCurrent() >= g_pendingExpiryTime))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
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
   int dir   = g_activeRetest.direction;

   if(dir > 0 && h1 > g_activeRetest.rangeHigh) g_activeRetest.rangeHigh = h1;
   if(dir < 0 && l1 < g_activeRetest.rangeLow)  g_activeRetest.rangeLow  = l1;

   if((dir > 0 && (c1 < g_activeRetest.fvg.zoneLow  || l1 < g_activeRetest.sweepExtreme)) ||
      (dir < 0 && (c1 > g_activeRetest.fvg.zoneHigh || h1 > g_activeRetest.sweepExtreme)))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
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

   // Anti-Chase & Retest Dealing-Range Guard: keep strong rejections, block extreme runaway chases (>1.45x ATR or >70% DR)
   double fvgSpan   = MathMax(g_activeRetest.fvg.zoneHigh - g_activeRetest.fvg.zoneLow,
                              SymbolInfoDouble(_Symbol, SYMBOL_POINT));
   double chaseDist = (dir > 0) ? (c1 - g_activeRetest.fvg.zoneHigh)
                                : (g_activeRetest.fvg.zoneLow - c1);
   double maxChase  = MathMin(MathMax(fvgSpan * InpMaxRetestChaseFVG, atrVal * 1.00), atrVal * 1.45);
   if(InpMaxRetestChaseFVG > 0.0 && chaseDist > maxChase)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("RETEST_CHASE_BLOCKED: %.1fp > %.1fp", chaseDist / g_pipSize, maxChase / g_pipSize),
                         StringFormat("{\"chase_pips\":%.2f,\"max_chase_pips\":%.2f,\"bars_waited\":%d}",
                                      chaseDist / g_pipSize, maxChase / g_pipSize, g_retestBarsWaited));
      return;
   }

   if(!ICT_CheckRetestDealingRange(dir, c1, g_activeRetest.rangeLow, g_activeRetest.rangeHigh,
                                   InpRequirePremiumDisc))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "RETEST_DEALING_RANGE",
                         StringFormat("{\"close\":%.5f,\"range_low\":%.5f,\"range_high\":%.5f,\"bars_waited\":%d}",
                                      c1, g_activeRetest.rangeLow, g_activeRetest.rangeHigh, g_retestBarsWaited));
      return;
   }

   string newsEv = "";
   if(g_news.IsNewsBlackout(TimeCurrent(), newsEv))
   {
      PrintFormat("[ICT22 NEWS BLOCK] Retest skipped during %s.", newsEv);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "RETEST_NEWS_BLOCKED: " + newsEv);
      if(InpCancelPendingOnNews) g_activeRetest.valid = false;
      return;
   }

   string pfReason = "", pfDetail = "";
   if(!BotBridge_CheckPortfolioCaps(_Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), pfReason + ": " + pfDetail);
      g_activeRetest.valid = false;
      return;
   }

   SICT_LiquidityPool pools[];
   ICT_CollectLiquidityPools(_Symbol, _Period, TimeCurrent(), g_tcfg,
                             InpUsePDHL, InpUsePWHL, InpUseAsianHL, InpUseLondonHL,
                             InpUseSwingLiquidity, InpSwingLookbackBars,
                             InpSwingLeft, InpSwingRight, pools,
                             InpStructureTF, InpUseEQHL, InpEQHLToleranceATR);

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

   // Limit orders enforce strict <=50% Discount / >=50% Premium; Retest-Close market fills allow rejection close up to 70%
   if(!forceMarket)
   {
      if(!ICT_CheckDealingRange(dir, entryPrice, setup.rangeLow, setup.rangeHigh,
                                InpRequirePremiumDisc, InpRequireOTE))
         return;
   }
   else
   {
      if(!ICT_CheckRetestDealingRange(dir, entryPrice, setup.rangeLow, setup.rangeHigh,
                                      InpRequirePremiumDisc))
         return;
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
   if(InpMinSLATR > 0.0 && atrVal > 0.0)
      minSLDist = MathMax(minSLDist, atrVal * InpMinSLATR);
   if(slDist < minSLDist * 0.70)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_MICRO_NOISE: %.1fp < %.1fp", slDist / g_pipSize, (minSLDist * 0.70) / g_pipSize));
      return;
   }
   if(slDist < minSLDist) slDist = minSLDist;

   if(InpMaxSLPips > 0.0 && slDist > (InpMaxSLPips * g_pipSize))
   {
      PrintFormat("[ICT22 SKIP] Structural SL %.1f pips exceeds InpMaxSLPips %.1f.", slDist / g_pipSize, InpMaxSLPips);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_TOO_WIDE: %.1fp > %.1fp", slDist / g_pipSize, InpMaxSLPips));
      return;
   }
   if(InpMaxSLATR > 0.0 && atrVal > 0.0 && slDist > (atrVal * InpMaxSLATR))
   {
      PrintFormat("[ICT22 SKIP] Structural SL %.2fx ATR exceeds InpMaxSLATR %.2f.", slDist / atrVal, InpMaxSLATR);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SL_ATR_CAP: %.2f > %.2f", slDist / atrVal, InpMaxSLATR));
      return;
   }

   slPrice = NormalizeDouble((dir > 0) ? (entryPrice - slDist) : (entryPrice + slDist), digits);

   // 2. Unswept Major Opposing Barrier Veto
   string blockPool = "";
   if(ICT_HasBlockingMajorBarrier(dir, entryPrice, slDist, InpMinMajorBarrierRR, pools, blockPool))
   {
      PrintFormat("[ICT22 SKIP] Unswept major opposing pool %s blocks path (< %.2fR).", blockPool, InpMinMajorBarrierRR);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), "BARRIER_VETO: " + blockPool);
      return;
   }

   // 3. Spread & Spread-to-SL Ratio Guard
   double spreadPips = ICT_GetCurrentSpreadPips(_Symbol, g_pipSize);
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SPREAD_TOO_WIDE: %.2fp > %.2fp", spreadPips, InpMaxSpreadPips));
      return;
   }

   double slPips = slDist / g_pipSize;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0 && ((spreadPips / slPips) * 100.0) > InpMaxSpreadToSLPct)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("SPREAD_SL_RATIO: %.1f%% > %.1f%%", (spreadPips / slPips) * 100.0, InpMaxSpreadToSLPct));
      return;
   }

   // 4. Take Profit: Unswept Opposing Liquidity Pool (clamped to [MinRR, MaxRR]) or Default R:R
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

   // 5. Lot Sizing & Margin Check
   double lots = ICT_CalculateLotSize(_Symbol, InpLotMode, InpRiskPercent, InpFixedLots, InpMaxLotSize, slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"), StringFormat("LOT_SIZE_ZERO: sl=%.1fp", slPips));
      return;
   }

   ENUM_ORDER_TYPE marginOrderType = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!ICT_CheckFreeMargin(marginOrderType, _Symbol, lots, entryPrice, 0.85))
   {
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
                         (dir > 0 ? "BUY" : "SELL"),
                         StringFormat("MARGIN_INSUFFICIENT: lots=%.2f free=%.2f", lots, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return;
   }

   // 6. Atomic Portfolio & Per-Symbol Slot Reservation + Submit Order
   string pfReason = "", pfDetail = "";
   if(!BotBridge_TryReservePortfolioSlot(InpMagicNumber, _Symbol, InpMaxTradesPerSymbolAll, InpMaxGlobalTrades, pfReason, pfDetail))
   {
      PrintFormat("[ICT22 CAP] %s: %s", pfReason, pfDetail);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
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
      g_lastEntryBarTime = g_lastBarTime;
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double fvgPips = (g_pipSize > 0.0) ? ((setup.fvg.zoneHigh - setup.fvg.zoneLow) / g_pipSize) : 0.0;
      double drPct = (setup.rangeHigh > setup.rangeLow) ? ((fillP - setup.rangeLow) / (setup.rangeHigh - setup.rangeLow) * 100.0) : 50.0;
      PrintFormat("[ICT22 %s OK] %s %.2f %s @ %.5f | SL=%.5f (%.1fp) | TP=%.5f (%s %.2fR) | Sweep=%s | MSS=%.5f | OB=%d SMT=%d | Ret=%u",
                  (useMarket ? "MKT" : "LIMIT"), (dir > 0 ? "BUY" : "SELL"), lots, _Symbol,
                  fillP, slPrice, slPips, tpPrice, tpTag, tpDist / slDist,
                  setup.sweepLabel, setup.mssLevel, (int)setup.fvg.hasOBConfluence,
                  (int)setup.hasSMT, g_trade.ResultRetcode());
      string featJson = StringFormat(
         "{\"strategy_family\":\"ICT_2022\",\"entry_exec\":\"%s\",\"sweep\":\"%s\",\"sweep_level\":%.*f,"
         "\"mss_level\":%.*f,\"ob\":%s,\"smt\":%s,\"tp_type\":\"%s\",\"sl_mode\":\"%s\","
         "\"fvg_pips\":%.2f,\"atr_pips\":%.2f,\"dealing_range_pct\":%.1f,\"retest_bars\":%d}",
         (useMarket ? "MARKET" : "LIMIT"), BotBridge_JsonEscape(setup.sweepLabel),
         digits, setup.sweepLevel, digits, setup.mssLevel,
         BotBridge_JsonBool(setup.fvg.hasOBConfluence), BotBridge_JsonBool(setup.hasSMT),
         tpTag, EnumToString(InpSLMode), fvgPips, (g_pipSize > 0.0 ? atrVal / g_pipSize : 0.0),
         drPct, (forceMarket ? g_retestBarsWaited : 0));
      BotBridge_LogTradeOpen(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period, tk,
                             (useMarket ? (dir > 0 ? "BUY" : "SELL") : (dir > 0 ? "BUY_LIMIT" : "SELL_LIMIT")),
                             lots, entryPrice, fillP, slPrice, tpPrice, spreadPips, atrVal,
                             StringFormat("Sweep=%s | TP=%s | OB=%d | SMT=%d | %s",
                                          setup.sweepLabel, tpTag, (int)setup.fvg.hasOBConfluence,
                                          (int)setup.hasSMT, InpTradeComment),
                             featJson, g_pipSize);
   }
   else
   {
      PrintFormat("[ICT22 ORDER ERR] %s %.2f %s @ %.5f | Ret=%u (%s)",
                  (dir > 0 ? "BUY" : "SELL"), lots, _Symbol, entryPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      BotBridge_LogOrderError(InpMagicNumber, "ICT_Forex_2022_EA", _Symbol, _Period,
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
   int kzId = GetActiveKillzone(ny);
   int bias = EvaluateBias2022(TimeCurrent());
   string biasStr = (bias == 1) ? "BULL" : ((bias == -1) ? "BEAR" : ((bias == 0) ? "BOTH" : "CONFLICT"));

   int tradesToday = 0, consecLosses = 0;
   ICT_GetDailySymbolStats(_Symbol, InpMagicNumber, tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   ICT_IsDailyLossLimitHit(InpMaxDailyLossPct, dailyPnLPct);

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.22 [%s] | %s %s (Struct=%s, SMT=%s)\n"
      "NY Time: %02d:%02d (%s) | KZ: %s | Bias: %s\n"
      "News: %s\n"
      "ATR: %.1f pips | Spread: %.1f pips | Pending: %d | Open: %d\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period),
      EnumToString(InpStructureTF), (StringLen(g_smtSymbol) > 0 ? g_smtSymbol : "OFF"),
      ny.hour, ny.min, (ICT_IsNewYorkDST_UTC(ICT_BrokerToUTC(TimeCurrent(), g_tcfg)) ? "EDT" : "EST"),
      ICT_KillzoneName(kzId), biasStr,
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
