//+------------------------------------------------------------------+
//|                                      SessionRangeBreakout_EA.mq5 |
//|          Asian / Pre-Session Range -> London & NY Breakout Bot   |
//|                                    Designed for MT5 (Wine / VPS) |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.00"
#property description "Institutional Session Range Breakout EA: measures Asian / pre-session box high & low,"
#property description "filters abnormal/holiday ranges, trades Closed-Candle Breakouts or OCO Pending Stop Orders,"
#property description "with partial TP, ATR/box SL & TP, end-of-day flat protection, and demo-first safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_SRB_EXEC_MODE
{
   SRB_EXEC_CLOSED_CANDLE = 0, // Closed-Candle Breakout Above/Below Box + Buffer
   SRB_EXEC_OCO_STOPS     = 1  // OCO Pending BuyStop & SellStop at Box Completion
};

enum ENUM_SRB_SL_MODE
{
   SRB_SL_OPPOSITE_BOX = 0, // Opposite Edge of Session Box (+ Buffer)
   SRB_SL_BOX_MIDPOINT = 1, // Midpoint (50%) of Session Box
   SRB_SL_ATR_MULTIPLE = 2  // ATR Multiple
};

enum ENUM_SRB_TP_MODE
{
   SRB_TP_RR_MULTIPLE     = 0, // Reward-to-Risk (R) Multiple of SL Distance
   SRB_TP_BOX_EXTENSION   = 1, // Multiple of Session Box Height
   SRB_TP_ATR_MULTIPLE    = 2  // ATR Multiple
};

enum ENUM_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   LOT_FIXED        = 1  // Fixed Lot Size
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Session Box & Breakout Window (Broker Server Time) ==="
input int                InpRangeStartHour        = 0;                       // Box Start Hour (0-23, supports overnight wrap)
input int                InpRangeStartMin         = 0;                       // Box Start Minute (0-59)
input int                InpRangeEndHour          = 7;                       // Box End / Breakout Start Hour (0-23)
input int                InpRangeEndMin           = 0;                       // Box End / Breakout Start Minute (0-59)
input int                InpTradeCutoffHour       = 16;                      // Last New Entry / Pending Expiry Hour (0-23)
input int                InpTradeCutoffMin        = 0;                       // Last New Entry / Pending Expiry Minute (0-59)
input bool               InpCloseAtDayEnd         = true;                    // Flatten Open Breakout Positions Before Rollover
input int                InpDayEndCloseHour       = 21;                      // End-of-Day Flatten Hour (0-23)
input int                InpDayEndCloseMin        = 30;                      // End-of-Day Flatten Minute (0-59)
input bool               InpEODCloseLosingOnly    = false;                   // EOD Flatten: Only Close Losing/Flat Trades (Keep Winners)
input bool               InpCloseBeforeWeekend    = false;                   // Flatten All Open Trades Before Weekend (Fri Flatten Time)

input group "=== 2. Box Quality & Breakout Confirmation Filters ==="
input ENUM_SRB_EXEC_MODE InpExecMode              = SRB_EXEC_CLOSED_CANDLE;  // Breakout Execution Mode
input bool               InpOneCancelsOther       = true;                    // OCO Mode: Cancel Opposite Pending Order on Trigger
input double             InpBreakoutBufferPips    = 2.0;                     // Breakout Trigger Buffer Outside Box (Pips)
input int                InpMinRangeBars          = 6;                       // Minimum Bars Inside Box Window (Skip Holidays)
input double             InpMinRangePips          = 12.0;                    // Minimum Box Height (Pips)
input double             InpMaxRangePips          = 65.0;                    // Maximum Box Height (Pips, 0 = Off)
input double             InpMaxRangeATRMult       = 5.5;                     // Max Box Height vs Chart ATR (0 = Off)
input double             InpMinBreakoutBodyATR    = 0.30;                    // Closed-Candle Mode: Min Body (x ATR, 0 = Off)
input double             InpMaxOvershootBoxMult   = 0.60;                    // Closed-Candle Mode: Max Close Overshoot (x Box, 0 = Off)
input bool               InpRequireFreshBreak     = true;                    // Closed-Candle Mode: Require Prior Close Inside Trigger

input group "=== 3. Trend & Momentum Filters ==="
input bool               InpUseTrendMAFilter      = true;                    // Align Breakout With Higher/Chart Trend MA
input ENUM_TIMEFRAMES    InpTrendMATF             = PERIOD_H1;               // Trend MA Timeframe
input int                InpTrendMAPeriod         = 200;                     // Trend MA Period
input ENUM_MA_METHOD     InpTrendMAMethod         = MODE_EMA;                // Trend MA Method
input bool               InpUseADXFilter          = true;                    // Closed-Candle Mode: Require ADX Momentum
input int                InpADXPeriod             = 14;                      // Chart ADX Period
input double             InpMinADX                = 18.0;                    // Minimum ADX on Breakout Candle

input group "=== 4. Stop Loss, Take Profit, Partial Close & Trailing ==="
input ENUM_SRB_SL_MODE   InpSLMode                = SRB_SL_OPPOSITE_BOX;     // Stop Loss Placement Mode
input double             InpMinSLPips             = 10.0;                    // Minimum Stop Loss Clamp (Pips)
input double             InpMaxSLPips             = 55.0;                    // Maximum Stop Loss Clamp (Pips, 0 = Off)
input int                InpATRPeriod             = 14;                      // ATR Period
input double             InpATRMultiplierSL       = 2.0;                     // Stop Loss ATR Multiplier (ATR SL Mode)
input ENUM_SRB_TP_MODE   InpTPMode                = SRB_TP_RR_MULTIPLE;      // Take Profit Placement Mode
input double             InpRewardRiskRatio       = 2.0;                     // Reward-to-Risk Multiple (R Mode)
input double             InpBoxTPMultiplier       = 1.5;                     // Box Height Multiplier (Box Extension TP Mode)
input double             InpATRMultiplierTP       = 3.5;                     // Take Profit ATR Multiplier (ATR TP Mode)
input bool               InpUsePartialClose       = true;                    // Close Partial Volume at 1st Target & Lock BE
input double             InpPartialTriggerR       = 1.0;                     // Partial Close Trigger (R Multiple of Initial Risk)
input double             InpPartialClosePct       = 50.0;                    // Partial Volume to Close (%)
input bool               InpUseBreakEven          = true;                    // Enable Break-Even Stop
input double             InpBETriggerR            = 1.0;                     // Break-Even Activation (R Multiple of Initial Risk)
input double             InpBELockPips            = 1.5;                     // Break-Even Locked Profit (Pips)
input bool               InpUseTrailingStop       = false;                   // Enable ATR Trailing Stop
input double             InpTrailStartATR         = 2.0;                     // Trailing Activation Profit (x ATR)
input double             InpTrailDistATR          = 1.5;                     // Trailing Distance Behind Price (x ATR)
input double             InpTrailStepATR          = 0.25;                    // Minimum Trail Step (x ATR)

input group "=== 5. Position Sizing & Risk Controls ==="
input ENUM_LOT_MODE      InpLotMode               = LOT_RISK_PERCENT;        // Position Sizing Mode
input double             InpRiskPercent           = 0.75;                    // Risk Per Trade (% Equity)
input double             InpFixedLots             = 0.01;                    // Fixed Lot Size
input double             InpMaxLotSize            = 3.0;                     // Maximum Allowed Lot Size
input double             InpMaxSpreadPips         = 2.2;                     // Max Allowed Spread (Pips, 0 = Off)
input double             InpMaxSpreadToSLPct      = 15.0;                    // Max Spread as % of SL Distance (0 = Off)
input int                InpMaxTradesPerDay       = 1;                       // Max Breakout Trades Per Day on This Symbol
input int                InpMaxPortfolioPositions = 4;                       // Max Simultaneous Open Positions (This Magic)
input double             InpMaxDailyLossPct       = 2.5;                     // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong              InpMaxSlippagePoints     = 15;                      // Max Slippage (Points)

input group "=== 6. Weekday, Visuals & Safety Guards ==="
input bool               InpAvoidFridayBreakout   = false;                   // Skip All Breakouts on Fridays
input int                InpFridayCutoffHour      = 16;                      // Friday Cutoff Hour (if Friday trading allowed)
input bool               InpDrawRangeBox          = true;                    // Draw Session Box & Trigger Lines on Chart
input bool               InpAllowLiveTrading      = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber           = 710100;                  // EA Magic Number
input string             InpTradeComment          = "SRB_Breakout";          // Order Comment
input bool               InpShowChartHUD          = true;                    // Display Status HUD on Chart
input string             InpTesterEquityFile      = "";                      // Strategy Tester Equity CSV (15m Bucket)

//+------------------------------------------------------------------+
//| Structs & Global State                                           |
//+------------------------------------------------------------------+
struct SessionBoxState
{
   datetime rangeStart;
   datetime rangeEnd;
   datetime cutoffTime;
   datetime flattenTime;
   double   high;
   double   low;
   int      bars;
   bool     computed;
   bool     valid;
   string   invalidReason;
   bool     ocoPlaced;
};

CTrade          g_trade;
SessionBoxState g_box;

int             g_hATR     = INVALID_HANDLE;
int             g_hADX     = INVALID_HANDLE;
int             g_hTrendMA = INVALID_HANDLE;

datetime        g_lastBarTime         = 0;
datetime        g_lastHudTime         = 0;
double          g_lastATR             = 0.0;
double          g_pipSize             = 0.0;
bool            g_dailyHalted         = false;
int             g_eqCsvHandle         = INVALID_HANDLE;
datetime        g_lastEqBucket        = 0;
datetime        g_marketClosedRetryAt = 0;
datetime        g_lastMarketClosedLog = 0;

// Track tickets already partially closed so we never partial-close twice
ulong           g_partialDoneTickets[];

double SRB_PipSize(const string symbol)
{
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   string up = symbol;
   StringToUpper(up);
   if(digits <= 2 && (StringFind(up, "DE30")   >= 0 || StringFind(up, "DE40")   >= 0 ||
                      StringFind(up, "UK100")  >= 0 || StringFind(up, "FTSE")   >= 0 ||
                      StringFind(up, "JP225")  >= 0 || StringFind(up, "NI225")  >= 0 ||
                      StringFind(up, "AUS200") >= 0 || StringFind(up, "HK50")   >= 0 ||
                      StringFind(up, "STOXX")  >= 0))
      return(1.0);
   return(BotBridge_PipSize(symbol));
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
            "Validate on Demo first or explicitly enable InpAllowLiveTrading=true.");
      return(INIT_FAILED);
   }

   if(InpRangeStartHour < 0 || InpRangeStartHour > 23 || InpRangeEndHour < 0 || InpRangeEndHour > 23 ||
      InpTradeCutoffHour < 0 || InpTradeCutoffHour > 23 || InpDayEndCloseHour < 0 || InpDayEndCloseHour > 23 ||
      InpRangeStartMin < 0 || InpRangeStartMin > 59 || InpRangeEndMin < 0 || InpRangeEndMin > 59 ||
      InpTradeCutoffMin < 0 || InpTradeCutoffMin > 59 || InpDayEndCloseMin < 0 || InpDayEndCloseMin > 59)
   {
      Print("[CONFIG ERROR] Invalid hour/minute parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpRangeStartHour == InpRangeEndHour && InpRangeStartMin == InpRangeEndMin)
   {
      Print("[CONFIG ERROR] Range start and end times cannot be identical.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMinRangePips < 0.0 || (InpMaxRangePips > 0.0 && InpMaxRangePips <= InpMinRangePips))
   {
      Print("[CONFIG ERROR] Invalid Min/Max Range Pips configuration.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMinSLPips <= 0.0 || (InpMaxSLPips > 0.0 && InpMaxSLPips < InpMinSLPips))
   {
      Print("[CONFIG ERROR] Require InpMinSLPips > 0 and (InpMaxSLPips == 0 or InpMaxSLPips >= InpMinSLPips).");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpADXPeriod <= 0 || InpTrendMAPeriod <= 0)
   {
      Print("[CONFIG ERROR] Indicator periods must be > 0.");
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
   if(InpUsePartialClose && (InpPartialClosePct <= 0.0 || InpPartialClosePct >= 100.0 || InpPartialTriggerR <= 0.0))
   {
      Print("[CONFIG ERROR] InpPartialClosePct must be in (0, 100) and InpPartialTriggerR > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_pipSize = SRB_PipSize(_Symbol);

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   g_hATR     = iATR(_Symbol, _Period, InpATRPeriod);
   g_hADX     = iADX(_Symbol, _Period, InpADXPeriod);
   g_hTrendMA = iMA(_Symbol, InpTrendMATF, InpTrendMAPeriod, 0, InpTrendMAMethod, PRICE_CLOSE);

   if(g_hATR == INVALID_HANDLE || g_hADX == INVALID_HANDLE || g_hTrendMA == INVALID_HANDLE)
   {
      PrintFormat("[INIT ERROR] Failed to create indicator handles. LastError=%d", GetLastError());
      ReleaseIndicators();
      return(INIT_FAILED);
   }

   g_eqCsvHandle         = INVALID_HANDLE;
   g_lastEqBucket        = 0;
   g_marketClosedRetryAt = 0;
   g_lastMarketClosedLog = 0;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   ResetBoxState();
   g_lastBarTime = iTime(_Symbol, _Period, 0);

   PrintFormat("[INIT OK] %s v1.00 on %s (%s) | Box=%02d:%02d-%02d:%02d | Cutoff=%02d:%02d | Mode=%s | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period),
               InpRangeStartHour, InpRangeStartMin, InpRangeEndHour, InpRangeEndMin,
               InpTradeCutoffHour, InpTradeCutoffMin, EnumToString(InpExecMode), InpMagicNumber);
   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, GetCurrentSpreadPips(), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                          StringFormat("%s | Box=%02d:%02d-%02d:%02d | Mode=%s | Risk=%.2f%%",
                                       InpTradeComment, InpRangeStartHour, InpRangeStartMin, InpRangeEndHour, InpRangeEndMin,
                                       EnumToString(InpExecMode), InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"exec_mode\":\"%s\",\"box_window\":\"%02d:%02d-%02d:%02d\","
                                       "\"cutoff\":\"%02d:%02d\",\"sl_mode\":\"%s\",\"tp_mode\":\"%s\",\"rr\":%.2f,"
                                       "\"risk_pct\":%.2f,\"min_range_pips\":%.1f,\"max_range_pips\":%.1f,"
                                       "\"use_partial\":%s,\"use_be\":%s,\"use_trail\":%s,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpExecMode),
                                       InpRangeStartHour, InpRangeStartMin, InpRangeEndHour, InpRangeEndMin,
                                       InpTradeCutoffHour, InpTradeCutoffMin, EnumToString(InpSLMode), EnumToString(InpTPMode),
                                       InpRewardRiskRatio, InpRiskPercent, InpMinRangePips, InpMaxRangePips,
                                       BotBridge_JsonBool(InpUsePartialClose), BotBridge_JsonBool(InpUseBreakEven),
                                       BotBridge_JsonBool(InpUseTrailingStop), InpMaxDailyLossPct));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_eqCsvHandle != INVALID_HANDLE)
   {
      datetime finalT = TimeCurrent();
      if(finalT > g_lastEqBucket)
         FileWrite(g_eqCsvHandle, TimeToString(finalT, TIME_DATE | TIME_MINUTES),
                   DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
                   DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
      FileFlush(g_eqCsvHandle);
      FileClose(g_eqCsvHandle);
      g_eqCsvHandle = INVALID_HANDLE;
   }
   ReleaseIndicators();
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
   {
      ObjectsDeleteAll(0, "SRB_Box_");
      Comment("");
   }
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

//+------------------------------------------------------------------+
//| Tester equity sampler (15m clock buckets) & trade readiness      |
//+------------------------------------------------------------------+
void RecordTesterEquityIfNewBucket()
{
   if(g_eqCsvHandle == INVALID_HANDLE) return;
   datetime nowT = TimeCurrent();
   if(nowT <= 0) return;
   datetime bucket = (nowT / 900) * 900;
   if(bucket == 0 || bucket == g_lastEqBucket) return;
   g_lastEqBucket = bucket;
   FileWrite(g_eqCsvHandle, TimeToString(bucket, TIME_DATE | TIME_MINUTES),
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
}

bool IsSymbolTradeReady()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return(false);
   datetime nowT = TimeCurrent();
   if(nowT > 0 && nowT < g_marketClosedRetryAt)
      return(false);
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return(false);
   if(tick.time <= 0 || (nowT - tick.time) > 300)
      return(false);
   if(tick.ask <= 0.0 || tick.bid <= 0.0 || tick.ask < tick.bid)
      return(false);
   return(true);
}

void HandleTradeFailure(const string opTag, const uint rc, const string dirStr = "",
                        const double reqPrice = 0.0, const double lots = 0.0,
                        const double sl = 0.0, const double tp = 0.0)
{
   if(rc == TRADE_RETCODE_NO_CHANGES)
      return;
   datetime nowT = TimeCurrent();
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF)
   {
      g_marketClosedRetryAt = nowT + 60;
      if(nowT - g_lastMarketClosedLog >= 3600)
      {
         g_lastMarketClosedLog = nowT;
         PrintFormat("[%s SKIP] %s paused 60s | rc=%u (%s)",
                     opTag, _Symbol, rc, g_trade.ResultRetcodeDescription());
      }
      return;
   }
   PrintFormat("[%s FAIL] %s | rc=%u (%s)",
               opTag, _Symbol, rc, g_trade.ResultRetcodeDescription());
   if(StringLen(dirStr) > 0)
      BotBridge_LogOrderError(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, dirStr,
                              rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                              reqPrice, lots, sl, tp, opTag);
}

//+------------------------------------------------------------------+
//| Release indicator handles                                        |
//+------------------------------------------------------------------+
void ReleaseIndicators()
{
   if(g_hATR     != INVALID_HANDLE) { IndicatorRelease(g_hATR);     g_hATR     = INVALID_HANDLE; }
   if(g_hADX     != INVALID_HANDLE) { IndicatorRelease(g_hADX);     g_hADX     = INVALID_HANDLE; }
   if(g_hTrendMA != INVALID_HANDLE) { IndicatorRelease(g_hTrendMA); g_hTrendMA = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| Reset cached daily box state                                     |
//+------------------------------------------------------------------+
void ResetBoxState()
{
   g_box.rangeStart    = 0;
   g_box.rangeEnd      = 0;
   g_box.cutoffTime    = 0;
   g_box.flattenTime   = 0;
   g_box.high          = 0.0;
   g_box.low           = 0.0;
   g_box.bars          = 0;
   g_box.computed      = false;
   g_box.valid         = false;
   g_box.invalidReason = "Waiting for box close";
   g_box.ocoPlaced     = false;
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   RecordTesterEquityIfNewBucket();

   if(Bars(_Symbol, _Period) < MathMax(InpATRPeriod, InpADXPeriod) + 20)
      return;

   datetime nowServer = TimeCurrent();

   // 1. Synchronize today's session timestamps & compute finalized box once now >= rangeEnd
   SyncDailySessionBox(nowServer);

   // 2. Manage OCO pending orders & cutoff/Friday expiration on every tick
   ManagePendingOrders(nowServer);

   // 3. End-of-day / Pre-weekend flat protection before rollover swaps/spread spikes
   MqlDateTime dtNow;
   TimeToStruct(nowServer, dtNow);
   bool isFridayFlatten = InpCloseBeforeWeekend && (dtNow.day_of_week == 5) &&
                          (g_box.flattenTime > 0 && nowServer >= g_box.flattenTime);

   if(isFridayFlatten)
   {
      if(CountPendingOrders() > 0)
         DeleteOwnPendingOrders("Weekend flatten");
      if(CountSymbolPositions() > 0)
         CloseOwnPositions("Weekend flatten", 0, false);
   }
   else if(InpCloseAtDayEnd)
   {
      if(g_box.flattenTime > 0 && nowServer >= g_box.flattenTime)
      {
         if(CountPendingOrders() > 0)
            DeleteOwnPendingOrders("End-of-day flatten");
         if(CountSymbolPositions() > 0)
            CloseOwnPositions((InpEODCloseLosingOnly ? "End-of-day flatten (losing only)" : "End-of-day flatten"),
                              0, InpEODCloseLosingOnly);
      }
      else if(g_box.rangeStart > 0 && HasStalePositionsBefore(g_box.rangeStart))
      {
         CloseOwnPositions("Prior-day stale position flatten", g_box.rangeStart, InpEODCloseLosingOnly);
      }
   }

   // 4. Manage Partial TP, Break-Even, and ATR Trailing on open positions
   ManageOpenPositions();

   // 5. Place OCO pending orders promptly once box completes (if SRB_EXEC_OCO_STOPS)
   if(InpExecMode == SRB_EXEC_OCO_STOPS && g_box.computed && g_box.valid && !g_box.ocoPlaced && !BotBridge_IsPaused(InpMagicNumber))
   {
      if(nowServer >= g_box.rangeEnd && nowServer < g_box.cutoffTime)
         TryPlaceOCOBracket(nowServer);
   }

   // 6. Closed-bar check for SRB_EXEC_CLOSED_CANDLE mode and HUD updates
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == 0)
      return;

   if(g_lastBarTime == 0)
   {
      g_lastBarTime = currentBarTime;
      return;
   }

   if(currentBarTime != g_lastBarTime)
   {
      g_lastBarTime = currentBarTime;
      OnNewBar(nowServer);
      g_lastHudTime = 0;
   }

   if(InpShowChartHUD && !MQLInfoInteger(MQL_OPTIMIZATION))
   {
      datetime nowLocal = TimeLocal();
      if(nowLocal - g_lastHudTime >= 5)
      {
         g_lastHudTime = nowLocal;
         UpdateChartHUD(nowServer);
      }
   }

   if(BotBridge_IsLiveRuntime())
      BotBridge_Heartbeat(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                          (g_dailyHalted ? "HALTED" : "ACTIVE"), InpTradeComment,
                          GetCurrentSpreadPips(), g_lastATR);
}

//+------------------------------------------------------------------+
//| Build today's session schedule and compute range once complete   |
//+------------------------------------------------------------------+
void SyncDailySessionBox(const datetime nowServer)
{
   MqlDateTime dt;
   TimeToStruct(nowServer, dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime dayMidnight = StructToTime(dt);

   int startSec   = InpRangeStartHour  * 3600 + InpRangeStartMin  * 60;
   int endSec     = InpRangeEndHour    * 3600 + InpRangeEndMin    * 60;
   int cutoffSec  = InpTradeCutoffHour * 3600 + InpTradeCutoffMin * 60;
   int flattenSec = InpDayEndCloseHour * 3600 + InpDayEndCloseMin * 60;

   datetime targetEnd = dayMidnight + endSec;
   datetime targetStart = (startSec < endSec)
                          ? (dayMidnight + startSec)
                          : (dayMidnight + startSec - 86400);

   datetime targetCutoff = dayMidnight + cutoffSec;
   if(targetCutoff <= targetEnd)
      targetCutoff += 86400;

   datetime targetFlatten = dayMidnight + flattenSec;
   if(targetFlatten <= targetEnd)
      targetFlatten += 86400;

   // New trading day detected -> reset box cache
   if(g_box.rangeEnd != targetEnd)
   {
      ResetBoxState();
      g_box.rangeStart  = targetStart;
      g_box.rangeEnd    = targetEnd;
      g_box.cutoffTime  = targetCutoff;
      g_box.flattenTime = targetFlatten;
   }

   if(g_box.computed || nowServer < g_box.rangeEnd)
      return;

   // Finalize box using all bars opening in [rangeStart, rangeEnd - 1]
   MqlRates rates[];
   int copied = CopyRates(_Symbol, _Period, g_box.rangeStart, g_box.rangeEnd - 1, rates);
   g_box.computed = true;

   if(copied < InpMinRangeBars)
   {
      g_box.valid = false;
      g_box.bars  = MathMax(copied, 0);
      g_box.invalidReason = StringFormat("Too few bars (%d < %d)", g_box.bars, InpMinRangeBars);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                         "NONE", "BOX_INVALID: " + g_box.invalidReason,
                         StringFormat("{\"bars\":%d,\"min_bars\":%d}", g_box.bars, InpMinRangeBars));
      return;
   }

   double hi = -DBL_MAX;
   double lo =  DBL_MAX;
   for(int i = 0; i < copied; i++)
   {
      if(rates[i].high > hi) hi = rates[i].high;
      if(rates[i].low  < lo) lo = rates[i].low;
   }

   g_box.high = hi;
   g_box.low  = lo;
   g_box.bars = copied;

   double boxPips = (g_pipSize > 0.0) ? ((hi - lo) / g_pipSize) : 0.0;
   if(boxPips < InpMinRangePips)
   {
      g_box.valid = false;
      g_box.invalidReason = StringFormat("Box %.1f pips < min %.1f", boxPips, InpMinRangePips);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                         "NONE", "BOX_TOO_NARROW: " + g_box.invalidReason,
                         StringFormat("{\"box_pips\":%.2f,\"min_pips\":%.2f,\"bars\":%d}", boxPips, InpMinRangePips, copied));
      return;
   }
   if(InpMaxRangePips > 0.0 && boxPips > InpMaxRangePips)
   {
      g_box.valid = false;
      g_box.invalidReason = StringFormat("Box %.1f pips > max %.1f", boxPips, InpMaxRangePips);
      BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                         "NONE", "BOX_TOO_WIDE: " + g_box.invalidReason,
                         StringFormat("{\"box_pips\":%.2f,\"max_pips\":%.2f,\"bars\":%d}", boxPips, InpMaxRangePips, copied));
      return;
   }

   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, 3, atrBuf) >= 2 && atrBuf[1] > 0.0)
   {
      g_lastATR = atrBuf[1];
      if(InpMaxRangeATRMult > 0.0 && (hi - lo) > atrBuf[1] * InpMaxRangeATRMult)
      {
         g_box.valid = false;
         g_box.invalidReason = StringFormat("Box > %.1fx ATR", InpMaxRangeATRMult);
         BotBridge_LogEvent("SETUP_SKIPPED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                            "NONE", "BOX_ATR_CAP: " + g_box.invalidReason,
                            StringFormat("{\"box_pips\":%.2f,\"atr_pips\":%.2f,\"max_mult\":%.2f}",
                                         boxPips, (g_pipSize > 0.0 ? atrBuf[1] / g_pipSize : 0.0), InpMaxRangeATRMult));
         return;
      }
   }

   g_box.valid         = true;
   g_box.invalidReason = "OK";
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   BotBridge_LogEvent("SETUP_ARMED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, "BOTH",
                      StringFormat("Box Ready [%.1f pips | %d bars]", boxPips, copied),
                      StringFormat("{\"box_high\":%.*f,\"box_low\":%.*f,\"box_pips\":%.2f,\"bars\":%d,\"atr_pips\":%.2f}",
                                   digits, hi, digits, lo, boxPips, copied, (g_pipSize > 0.0 ? g_lastATR / g_pipSize : 0.0)));

   if(InpDrawRangeBox && !MQLInfoInteger(MQL_OPTIMIZATION))
      DrawSessionBoxObjects();
}

//+------------------------------------------------------------------+
//| Closed-bar evaluation (Closed-Candle Breakout Mode)              |
//+------------------------------------------------------------------+
void OnNewBar(const datetime nowServer)
{
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, 3, atrBuf) < 3)
      return;
   g_lastATR = atrBuf[1];

   if(InpExecMode != SRB_EXEC_CLOSED_CANDLE)
      return;

   if(!g_box.computed || !g_box.valid)
      return;

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   // Signal bar [1] must have opened at or after rangeEnd, and current time must be before cutoff
   datetime bar1Time = iTime(_Symbol, _Period, 1);
   if(bar1Time < g_box.rangeEnd || nowServer >= g_box.cutoffTime)
      return;

   if(!IsSymbolTradeReady())
      return;

   if(!CanOpenNewBreakout(nowServer))
      return;

   double open1  = iOpen(_Symbol, _Period, 1);
   double close1 = iClose(_Symbol, _Period, 1);
   double close2 = iClose(_Symbol, _Period, 2);
   if(open1 <= 0.0 || close1 <= 0.0)
      return;

   double bufferDist   = InpBreakoutBufferPips * g_pipSize;
   double upperTrigger = g_box.high + bufferDist;
   double lowerTrigger = g_box.low  - bufferDist;
   double boxHeight    = g_box.high - g_box.low;

   int signal = 0;
   if(close1 > upperTrigger && close1 > open1 && (!InpRequireFreshBreak || close2 <= upperTrigger))
      signal = 1;
   else if(close1 < lowerTrigger && close1 < open1 && (!InpRequireFreshBreak || close2 >= lowerTrigger))
      signal = -1;

   if(signal == 0)
      return;

   string sigDir = (signal > 0) ? "BUY" : "SELL";

   // Candle body momentum & anti-chase overshoot guard
   double body = MathAbs(close1 - open1);
   if(InpMinBreakoutBodyATR > 0.0 && body < atrBuf[1] * InpMinBreakoutBodyATR)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                  "BREAKOUT_BODY_WEAK", StringFormat("%s body=%.2fx ATR < %.2f", sigDir, (atrBuf[1] > 0 ? body / atrBuf[1] : 0.0), InpMinBreakoutBodyATR));
      return;
   }

   if(InpMaxOvershootBoxMult > 0.0 && boxHeight > 0.0)
   {
      double overshoot = (signal > 0) ? (close1 - upperTrigger) : (lowerTrigger - close1);
      if(overshoot > boxHeight * InpMaxOvershootBoxMult)
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                     "BREAKOUT_OVERSHOOT", StringFormat("%s overshoot=%.2fx box > %.2f", sigDir, overshoot / boxHeight, InpMaxOvershootBoxMult));
         return;
      }
   }

   // ADX momentum check
   double adxVal = 0.0;
   if(InpUseADXFilter)
   {
      double adxBuf[];
      ArraySetAsSeries(adxBuf, true);
      if(CopyBuffer(g_hADX, 0, 0, 3, adxBuf) < 2 || adxBuf[1] < InpMinADX)
      {
         adxVal = (ArraySize(adxBuf) >= 2) ? adxBuf[1] : 0.0;
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                     "ADX_TOO_LOW", StringFormat("%s ADX=%.1f < %.1f", sigDir, adxVal, InpMinADX));
         return;
      }
      adxVal = adxBuf[1];
   }

   // Macro Trend MA alignment check
   if(!CheckTrendAlignment(signal, close1))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                  "TREND_MA_MISMATCH", sigDir);
      return;
   }

   // Compute SL & TP distances, check spread guards, and execute market order
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entryPrice = (signal > 0) ? ask : bid;

   double slDist = 0.0, tpDist = 0.0;
   ComputeBreakoutSLTP(signal, entryPrice, atrBuf[1], slDist, tpDist);

   if(!CheckSpreadGuards(slDist))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                  "SPREAD_GUARD_FAILED", StringFormat("%s spread=%.2fp", sigDir, GetCurrentSpreadPips()));
      return;
   }

   double lots = CalculateLotSize(slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, "LOT_SIZE_ZERO", sigDir);
      return;
   }

   ExecuteMarketBreakout(signal, lots, entryPrice, slDist, tpDist, adxVal);
}

//+------------------------------------------------------------------+
//| Place OCO BuyStop / SellStop bracket once session box closes     |
//+------------------------------------------------------------------+
void TryPlaceOCOBracket(const datetime nowServer)
{
   // Mark attempted once we either place orders or exceed daily cap
   if(GetTradesToday() >= InpMaxTradesPerDay || CountSymbolPositions() > 0 || CountPendingOrders() > 0)
   {
      g_box.ocoPlaced = true;
      return;
   }

   if(!IsSymbolTradeReady())
      return;

   if(!CanOpenNewBreakout(nowServer))
      return;

   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, 3, atrBuf) < 2 || atrBuf[1] <= 0.0)
      return;
   g_lastATR = atrBuf[1];

   int    digits     = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask        = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid        = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop    = GetBrokerMinStopDistance();
   double bufferDist = InpBreakoutBufferPips * g_pipSize;

   double buyTrigger  = NormalizeDouble(MathMax(g_box.high + bufferDist, ask + minStop), digits);
   double sellTrigger = NormalizeDouble(MathMin(g_box.low  - bufferDist, bid - minStop), digits);

   bool allowBuy  = CheckTrendAlignment(1,  buyTrigger);
   bool allowSell = CheckTrendAlignment(-1, sellTrigger);

   bool anyPlaced = false;

   if(allowBuy)
   {
      double slDist = 0.0, tpDist = 0.0;
      ComputeBreakoutSLTP(1, buyTrigger, atrBuf[1], slDist, tpDist);
      if(CheckSpreadGuards(slDist))
      {
         double lots = CalculateLotSize(slDist);
         if(lots > 0.0 && HasFreeMargin(ORDER_TYPE_BUY, lots, buyTrigger))
         {
            double sl = NormalizeDouble(buyTrigger - slDist, digits);
            double tp = NormalizeDouble(buyTrigger + tpDist, digits);
            if(g_trade.BuyStop(lots, buyTrigger, _Symbol, sl, tp, ORDER_TIME_GTC, 0, InpTradeComment))
            {
               PrintFormat("[OCO BUYSTOP] %.2f %s @ %.5f | SL=%.5f | TP=%.5f", lots, _Symbol, buyTrigger, sl, tp);
               double bPips = (g_pipSize > 0.0) ? ((g_box.high - g_box.low) / g_pipSize) : 0.0;
               string ocoFeat = StringFormat("{\"strategy_family\":\"SessionRangeBreakout\",\"exec_mode\":\"OCO_STOP\","
                                             "\"box_high\":%.*f,\"box_low\":%.*f,\"box_pips\":%.2f,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\"}",
                                             digits, g_box.high, digits, g_box.low, bPips, EnumToString(InpSLMode), EnumToString(InpTPMode));
               BotBridge_LogTradeOpen(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                      g_trade.ResultOrder(), "BUY_STOP", lots, buyTrigger, buyTrigger, sl, tp,
                                      GetCurrentSpreadPips(), atrBuf[1], "OCO_" + InpTradeComment, ocoFeat, g_pipSize);
               anyPlaced = true;
            }
            else
            {
               HandleTradeFailure("OCO_BUYSTOP", g_trade.ResultRetcode(), "BUY_STOP", buyTrigger, lots, sl, tp);
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
   }

   if(allowSell && IsSymbolTradeReady())
   {
      double slDist = 0.0, tpDist = 0.0;
      ComputeBreakoutSLTP(-1, sellTrigger, atrBuf[1], slDist, tpDist);
      if(CheckSpreadGuards(slDist))
      {
         double lots = CalculateLotSize(slDist);
         if(lots > 0.0 && HasFreeMargin(ORDER_TYPE_SELL, lots, sellTrigger))
         {
            double sl = NormalizeDouble(sellTrigger + slDist, digits);
            double tp = NormalizeDouble(sellTrigger - tpDist, digits);
            if(g_trade.SellStop(lots, sellTrigger, _Symbol, sl, tp, ORDER_TIME_GTC, 0, InpTradeComment))
            {
               PrintFormat("[OCO SELLSTOP] %.2f %s @ %.5f | SL=%.5f | TP=%.5f", lots, _Symbol, sellTrigger, sl, tp);
               double bPips = (g_pipSize > 0.0) ? ((g_box.high - g_box.low) / g_pipSize) : 0.0;
               string ocoFeat = StringFormat("{\"strategy_family\":\"SessionRangeBreakout\",\"exec_mode\":\"OCO_STOP\","
                                             "\"box_high\":%.*f,\"box_low\":%.*f,\"box_pips\":%.2f,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\"}",
                                             digits, g_box.high, digits, g_box.low, bPips, EnumToString(InpSLMode), EnumToString(InpTPMode));
               BotBridge_LogTradeOpen(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                      g_trade.ResultOrder(), "SELL_STOP", lots, sellTrigger, sellTrigger, sl, tp,
                                      GetCurrentSpreadPips(), atrBuf[1], "OCO_" + InpTradeComment, ocoFeat, g_pipSize);
               anyPlaced = true;
            }
            else
            {
               HandleTradeFailure("OCO_SELLSTOP", g_trade.ResultRetcode(), "SELL_STOP", sellTrigger, lots, sl, tp);
            }
         }
      }
   }

   if(anyPlaced || (!allowBuy && !allowSell))
      g_box.ocoPlaced = true;
}

//+------------------------------------------------------------------+
//| Manage OCO cancellation and cutoff expiration of pending orders  |
//+------------------------------------------------------------------+
void ManagePendingOrders(const datetime nowServer)
{
   int pending = CountPendingOrders();
   if(pending == 0)
      return;

   MqlDateTime dt;
   TimeToStruct(nowServer, dt);
   if(dt.day_of_week == 5 && (InpAvoidFridayBreakout || dt.hour >= InpFridayCutoffHour))
   {
      DeleteOwnPendingOrders("Friday breakout cutoff");
      return;
   }

   if(g_box.cutoffTime > 0 && nowServer >= g_box.cutoffTime)
   {
      DeleteOwnPendingOrders("Session cutoff expired");
      return;
   }

   if(g_box.rangeEnd > 0 && HasPendingOrderBefore(g_box.rangeEnd))
   {
      DeleteOwnPendingOrders("Stale prior-day pending order");
      return;
   }

   int tradesToday = GetTradesToday();
   if((InpOneCancelsOther && (CountSymbolPositions() > 0 || tradesToday > 0)) ||
      (InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay))
   {
      DeleteOwnPendingOrders("OCO / Daily trade cap reached");
   }
}

//+------------------------------------------------------------------+
//| Compute SL & TP distances for Buy (+1) or Sell (-1)              |
//+------------------------------------------------------------------+
void ComputeBreakoutSLTP(const int signal, const double entryPrice, const double atrVal,
                         double &outSLDist, double &outTPDist)
{
   double bufferDist = InpBreakoutBufferPips * g_pipSize;
   double boxHeight  = g_box.high - g_box.low;
   double boxMid     = (g_box.high + g_box.low) * 0.5;

   if(InpSLMode == SRB_SL_OPPOSITE_BOX)
   {
      double rawSL = (signal > 0) ? (entryPrice - (g_box.low - bufferDist))
                                  : ((g_box.high + bufferDist) - entryPrice);
      outSLDist = rawSL;
   }
   else if(InpSLMode == SRB_SL_BOX_MIDPOINT)
   {
      double rawSL = (signal > 0) ? (entryPrice - boxMid) : (boxMid - entryPrice);
      outSLDist = rawSL;
   }
   else
   {
      outSLDist = atrVal * InpATRMultiplierSL;
   }

   double minSL = MathMax(InpMinSLPips * g_pipSize, GetBrokerMinStopDistance());
   double maxSL = InpMaxSLPips * g_pipSize;
   if(outSLDist < minSL) outSLDist = minSL;
   if(InpMaxSLPips > 0.0 && maxSL > minSL && outSLDist > maxSL) outSLDist = maxSL;

   if(InpTPMode == SRB_TP_RR_MULTIPLE)
      outTPDist = outSLDist * InpRewardRiskRatio;
   else if(InpTPMode == SRB_TP_BOX_EXTENSION && boxHeight > 0.0)
      outTPDist = boxHeight * InpBoxTPMultiplier;
   else
      outTPDist = atrVal * InpATRMultiplierTP;

   double minStop = GetBrokerMinStopDistance();
   if(outTPDist < minStop)
      outTPDist = minStop;
}

//+------------------------------------------------------------------+
//| Shared pre-entry risk, permission, Friday, and cap checks        |
//+------------------------------------------------------------------+
bool CanOpenNewBreakout(const datetime nowServer)
{
   if(!IsSymbolTradeReady())
      return(false);

   if(CountSymbolPositions() > 0)
      return(false);
   if(InpMaxPortfolioPositions > 0 && CountPortfolioPositions() >= InpMaxPortfolioPositions)
      return(false);

   MqlDateTime dt;
   TimeToStruct(nowServer, dt);
   if(dt.day_of_week == 5)
   {
      if(InpAvoidFridayBreakout || dt.hour >= InpFridayCutoffHour)
         return(false);
   }

   if(InpMaxTradesPerDay > 0 && GetTradesToday() >= InpMaxTradesPerDay)
      return(false);

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      BotBridge_LogRiskGuard(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f}", dailyPnLPct, InpMaxDailyLossPct));
      return(false);
   }
   g_dailyHalted = false;
   return(true);
}

//+------------------------------------------------------------------+
//| Check Trend MA filter alignment                                  |
//+------------------------------------------------------------------+
bool CheckTrendAlignment(const int signal, const double refPrice)
{
   if(!InpUseTrendMAFilter)
      return(true);

   if(Bars(_Symbol, InpTrendMATF) < InpTrendMAPeriod + 3)
      return(false);

   double maBuf[];
   ArraySetAsSeries(maBuf, true);
   if(CopyBuffer(g_hTrendMA, 0, 0, 3, maBuf) < 2 || maBuf[1] <= 0.0)
      return(false);

   if(signal > 0 && refPrice <= maBuf[1]) return(false);
   if(signal < 0 && refPrice >= maBuf[1]) return(false);
   return(true);
}

//+------------------------------------------------------------------+
//| Check absolute spread & spread-to-SL ratio                       |
//+------------------------------------------------------------------+
bool CheckSpreadGuards(const double slDist)
{
   double spreadPips = GetCurrentSpreadPips();
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
      return(false);

   double slPips = (g_pipSize > 0.0) ? (slDist / g_pipSize) : 0.0;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0)
   {
      if((spreadPips / slPips) * 100.0 > InpMaxSpreadToSLPct)
         return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| Check sufficient free margin                                     |
//+------------------------------------------------------------------+
bool HasFreeMargin(const ENUM_ORDER_TYPE orderType, const double lots, const double price)
{
   double marginRequired = 0.0;
   if(!OrderCalcMargin(orderType, _Symbol, lots, price, marginRequired))
      return(false);
   return(marginRequired <= AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85);
}

//+------------------------------------------------------------------+
//| Execute market Buy/Sell breakout                                 |
//+------------------------------------------------------------------+
bool ExecuteMarketBreakout(const int signal, const double lots, const double entryPrice,
                           const double slDist, const double tpDist, const double adxVal = 0.0)
{
   if(!IsSymbolTradeReady())
      return(false);

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   ENUM_ORDER_TYPE orderType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(!HasFreeMargin(orderType, lots, entryPrice))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                  "MARGIN_INSUFFICIENT", StringFormat("lots=%.2f free=%.2f", lots, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return(false);
   }

   double sl = (signal > 0) ? NormalizeDouble(entryPrice - slDist, digits)
                            : NormalizeDouble(entryPrice + slDist, digits);
   double tp = (signal > 0) ? NormalizeDouble(entryPrice + tpDist, digits)
                            : NormalizeDouble(entryPrice - tpDist, digits);

   bool ok = (signal > 0)
             ? g_trade.Buy(lots, _Symbol, entryPrice, sl, tp, InpTradeComment)
             : g_trade.Sell(lots, _Symbol, entryPrice, sl, tp, InpTradeComment);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      double bPips = (g_pipSize > 0.0) ? ((g_box.high - g_box.low) / g_pipSize) : 0.0;
      PrintFormat("[BREAKOUT OK] %s %.2f %s @ %.5f | SL=%.5f | TP=%.5f | Box=[%.5f..%.5f]",
                  (signal > 0 ? "BUY" : "SELL"), lots, _Symbol, fillP, sl, tp, g_box.low, g_box.high);
      string featJson = StringFormat(
         "{\"strategy_family\":\"SessionRangeBreakout\",\"exec_mode\":\"CLOSED_CANDLE\","
         "\"box_high\":%.*f,\"box_low\":%.*f,\"box_pips\":%.2f,\"box_bars\":%d,\"adx\":%.2f,"
         "\"atr_pips\":%.2f,\"sl_mode\":\"%s\",\"tp_mode\":\"%s\"}",
         digits, g_box.high, digits, g_box.low, bPips, g_box.bars, adxVal,
         (g_pipSize > 0.0 ? g_lastATR / g_pipSize : 0.0), EnumToString(InpSLMode), EnumToString(InpTPMode));
      BotBridge_LogTradeOpen(InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, tk,
                             (signal > 0 ? "BUY" : "SELL"), lots, entryPrice, fillP, sl, tp,
                             GetCurrentSpreadPips(), g_lastATR, InpTradeComment, featJson, g_pipSize);
      return(true);
   }

   HandleTradeFailure("BREAKOUT", g_trade.ResultRetcode(), (signal > 0 ? "BUY" : "SELL"),
                      entryPrice, lots, sl, tp);
   return(false);
}

//+------------------------------------------------------------------+
//| Partial Take-Profit, Break-Even, and ATR Trailing management     |
//+------------------------------------------------------------------+
void ManageOpenPositions()
{
   int total = PositionsTotal();
   if(total == 0)
      return;
   if(!IsSymbolTradeReady())
      return;

   double atrDist = g_lastATR;
   if(atrDist <= 0.0)
   {
      double atrBuf[];
      ArraySetAsSeries(atrBuf, true);
      if(CopyBuffer(g_hATR, 0, 0, 2, atrBuf) >= 2)
      {
         atrDist = atrBuf[1];
         g_lastATR = atrDist;
      }
   }

   int    digits   = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask      = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid      = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop  = GetBrokerMinStopDistance();
   double freeze   = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double volMin   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double volStep  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   int    volDig   = GetVolumeDigits(volStep);

   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   posType   = PositionGetInteger(POSITION_TYPE);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL = PositionGetDouble(POSITION_SL);
      double currentTP = PositionGetDouble(POSITION_TP);
      double volume    = PositionGetDouble(POSITION_VOLUME);

      // Estimate initial 1R distance from current SL (before BE move) or fallback to TP / R:R
      double initialRiskDist = 0.0;
      if(posType == POSITION_TYPE_BUY && currentSL > 0.0 && currentSL < openPrice)
         initialRiskDist = openPrice - currentSL;
      else if(posType == POSITION_TYPE_SELL && currentSL > openPrice)
         initialRiskDist = currentSL - openPrice;
      else if(currentTP > 0.0 && InpRewardRiskRatio > 0.0)
         initialRiskDist = MathAbs(currentTP - openPrice) / InpRewardRiskRatio;
      else if(atrDist > 0.0)
         initialRiskDist = atrDist * InpATRMultiplierSL;

      double profitDist = (posType == POSITION_TYPE_BUY) ? (bid - openPrice) : (openPrice - ask);

      // 1. Partial Close at InpPartialTriggerR
      if(InpUsePartialClose && initialRiskDist > 0.0 && profitDist >= initialRiskDist * InpPartialTriggerR &&
         !IsTicketPartialDone(ticket))
      {
         double closeVol = MathFloor((volume * (InpPartialClosePct / 100.0)) / volStep) * volStep;
         closeVol = NormalizeDouble(closeVol, volDig);
         double remainVol = NormalizeDouble(volume - closeVol, volDig);

         if(closeVol >= volMin && remainVol >= volMin)
         {
            if(g_trade.PositionClosePartial(ticket, closeVol))
            {
               MarkTicketPartialDone(ticket);
               PrintFormat("[PARTIAL TP] Ticket=%I64u closed %.2f lots at +%.2fR.", ticket, closeVol, InpPartialTriggerR);
               BotBridge_LogTradeManage("TRADE_PARTIAL_TP", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                        ticket, (posType == POSITION_TYPE_BUY ? "BUY" : "SELL"),
                                        StringFormat("Closed %.2f/%.2f lots at +%.2fR", closeVol, volume, InpPartialTriggerR),
                                        StringFormat("{\"ticket\":%I64u,\"closed_vol\":%.2f,\"rem_vol\":%.2f,\"trigger_r\":%.2f}",
                                                     ticket, closeVol, remainVol, InpPartialTriggerR));
               continue; // Position ticket/volume updated; manage SL on next tick
            }
            else
            {
               HandleTradeFailure("PARTIAL_TP", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
         else
         {
            MarkTicketPartialDone(ticket); // Lot too small to split
         }
      }

      // 2. Break-Even & ATR Trailing Stop
      double newSL = currentSL;
      bool isBEMove = false, isTrailMove = false;
      if(posType == POSITION_TYPE_BUY)
      {
         if(InpUseBreakEven && initialRiskDist > 0.0 && profitDist >= initialRiskDist * InpBETriggerR)
         {
            double beSL = NormalizeDouble(openPrice + InpBELockPips * g_pipSize, digits);
            if(beSL > newSL && (bid - beSL) >= minStop) { newSL = beSL; isBEMove = true; }
         }
         if(InpUseTrailingStop && atrDist > 0.0 && profitDist >= atrDist * InpTrailStartATR)
         {
            double trailSL = NormalizeDouble(bid - atrDist * InpTrailDistATR, digits);
            if(trailSL > openPrice && (trailSL - newSL) >= atrDist * InpTrailStepATR && (bid - trailSL) >= minStop)
            {
               newSL = trailSL;
               isTrailMove = true;
            }
         }
         if(newSL > currentSL + _Point && (currentSL == 0.0 || MathAbs(bid - currentSL) > freeze))
         {
            if(g_trade.PositionModify(ticket, newSL, currentTP))
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED"),
                                        InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, ticket, "BUY",
                                        StringFormat("SL %.*f -> %.*f", digits, currentSL, digits, newSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"atr\":%.*f}",
                                                     ticket, digits, currentSL, digits, newSL, digits, atrDist));
            else
            {
               HandleTradeFailure("POS_MOD", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
      else if(posType == POSITION_TYPE_SELL)
      {
         if(InpUseBreakEven && initialRiskDist > 0.0 && profitDist >= initialRiskDist * InpBETriggerR)
         {
            double beSL = NormalizeDouble(openPrice - InpBELockPips * g_pipSize, digits);
            if((newSL == 0.0 || beSL < newSL) && (beSL - ask) >= minStop) { newSL = beSL; isBEMove = true; }
         }
         if(InpUseTrailingStop && atrDist > 0.0 && profitDist >= atrDist * InpTrailStartATR)
         {
            double trailSL = NormalizeDouble(ask + atrDist * InpTrailDistATR, digits);
            if(trailSL < openPrice && (newSL == 0.0 || (newSL - trailSL) >= atrDist * InpTrailStepATR) && (trailSL - ask) >= minStop)
            {
               newSL = trailSL;
               isTrailMove = true;
            }
         }
         if(newSL > 0.0 && (currentSL == 0.0 || newSL < currentSL - _Point) &&
            (currentSL == 0.0 || MathAbs(currentSL - ask) > freeze))
         {
            if(g_trade.PositionModify(ticket, newSL, currentTP))
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED"),
                                        InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period, ticket, "SELL",
                                        StringFormat("SL %.*f -> %.*f", digits, currentSL, digits, newSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"atr\":%.*f}",
                                                     ticket, digits, currentSL, digits, newSL, digits, atrDist));
            else
            {
               HandleTradeFailure("POS_MOD", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Track partial-closed position tickets                            |
//+------------------------------------------------------------------+
bool IsTicketPartialDone(const ulong ticket)
{
   int n = ArraySize(g_partialDoneTickets);
   for(int i = 0; i < n; i++)
      if(g_partialDoneTickets[i] == ticket)
         return(true);
   return(false);
}

void MarkTicketPartialDone(const ulong ticket)
{
   int n = ArraySize(g_partialDoneTickets);
   if(n > 200)
      ArrayRemove(g_partialDoneTickets, 0, 100);
   n = ArraySize(g_partialDoneTickets);
   ArrayResize(g_partialDoneTickets, n + 1);
   g_partialDoneTickets[n] = ticket;
}

//+------------------------------------------------------------------+
//| Position sizing                                                  |
//+------------------------------------------------------------------+
double CalculateLotSize(const double slDistPrice)
{
   double volMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0)
      return(0.0);

   double rawLots = InpFixedLots;
   if(InpLotMode == LOT_RISK_PERCENT)
   {
      if(slDistPrice <= 0.0) return(0.0);
      double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0)
         return(0.0);

      double riskMoney   = AccountInfoDouble(ACCOUNT_EQUITY) * (InpRiskPercent / 100.0);
      double moneyPerLot = (slDistPrice / tickSize) * tickValue;
      if(moneyPerLot <= 0.0) return(0.0);
      rawLots = riskMoney / moneyPerLot;
   }

   double cappedMax = MathMin(volMax, InpMaxLotSize);
   double stepped   = MathFloor(rawLots / volStep) * volStep;
   if(stepped < volMin)
   {
      if(InpLotMode == LOT_FIXED) stepped = volMin;
      else return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep) * volStep;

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

//+------------------------------------------------------------------+
//| Pending order & open position helpers                            |
//+------------------------------------------------------------------+
int CountPendingOrders()
{
   int count = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      count++;
   }
   return(count);
}

bool HasPendingOrderBefore(const datetime cutoff)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      datetime setupT = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(setupT > 0 && setupT < cutoff)
         return(true);
   }
   return(false);
}

bool HasStalePositionsBefore(const datetime cutoff)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      datetime openT = (datetime)PositionGetInteger(POSITION_TIME);
      if(openT > 0 && openT < cutoff)
         return(true);
   }
   return(false);
}

void DeleteOwnPendingOrders(const string reason)
{
   if(!IsSymbolTradeReady())
      return;

   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      long oType = OrderGetInteger(ORDER_TYPE);
      string dirStr = (oType == ORDER_TYPE_BUY_STOP || oType == ORDER_TYPE_BUY_LIMIT) ? "BUY" : "SELL";
      if(g_trade.OrderDelete(ticket))
      {
         PrintFormat("[ORDER DEL] Ticket=%I64u deleted (%s).", ticket, reason);
         BotBridge_LogTradeManage("PENDING_CANCELED", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                  ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"reason\":\"%s\"}", ticket, BotBridge_JsonEscape(reason)));
      }
      else
      {
         HandleTradeFailure("ORDER_DEL", g_trade.ResultRetcode());
         if(TimeCurrent() < g_marketClosedRetryAt)
            break;
      }
   }
}

void CloseOwnPositions(const string reason, const datetime onlyOpenedBefore = 0, const bool losingOnly = false)
{
   if(!IsSymbolTradeReady())
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if(onlyOpenedBefore > 0 && (datetime)PositionGetInteger(POSITION_TIME) >= onlyOpenedBefore) continue;
      double prof = PositionGetDouble(POSITION_PROFIT);
      double swap = PositionGetDouble(POSITION_SWAP);
      if(losingOnly && (prof + swap) > 0.0) continue;
      string dirStr = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      double vol = PositionGetDouble(POSITION_VOLUME);
      if(g_trade.PositionClose(ticket))
      {
         PrintFormat("[CLOSE OK] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("EOD_FLATTEN", InpMagicNumber, "SessionRangeBreakout_EA", _Symbol, _Period,
                                  ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f,\"reason\":\"%s\"}",
                                               ticket, vol, prof, BotBridge_JsonEscape(reason)));
      }
      else
      {
         HandleTradeFailure("POS_CLOSE", g_trade.ResultRetcode());
         if(TimeCurrent() < g_marketClosedRetryAt)
            break;
      }
   }
}

int CountSymbolPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      count++;
   }
   return(count);
}

int CountPortfolioPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      count++;
   }
   return(count);
}

//+------------------------------------------------------------------+
//| Restart-safe entry count for current session day                 |
//+------------------------------------------------------------------+
int GetTradesToday()
{
   datetime fromTime = (g_box.rangeEnd > 0) ? g_box.rangeEnd : GetServerDayStart();
   if(TimeCurrent() < fromTime)
      fromTime = GetServerDayStart();

   if(!HistorySelect(fromTime, TimeCurrent()))
      return(0);

   int entries = 0;
   int deals   = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket == 0) continue;
      if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetInteger(dealTicket, DEAL_ENTRY) == DEAL_ENTRY_IN)
         entries++;
   }
   return(entries);
}

//+------------------------------------------------------------------+
//| Daily Loss Circuit Breaker                                       |
//+------------------------------------------------------------------+
bool IsDailyLossLimitHit(double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(InpMaxDailyLossPct <= 0.0)
      return(false);

   datetime dayStart = GetServerDayStart();
   double realizedToday = 0.0;
   if(HistorySelect(dayStart, TimeCurrent()))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong dealTicket = HistoryDealGetTicket(i);
         if(dealTicket == 0) continue;
         long entry = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
         {
            realizedToday += HistoryDealGetDouble(dealTicket, DEAL_PROFIT)
                           + HistoryDealGetDouble(dealTicket, DEAL_SWAP)
                           + HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
         }
      }
   }

   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double floatingPnL = AccountInfoDouble(ACCOUNT_PROFIT);
   double dayStartBal = balance - realizedToday;
   if(dayStartBal <= 0.0) return(false);

   outDailyPnLPct = ((realizedToday + floatingPnL) / dayStartBal) * 100.0;
   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

datetime GetServerDayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return(StructToTime(dt));
}

double GetCurrentSpreadPips()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   return((g_pipSize > 0.0) ? ((ask - bid) / g_pipSize) : 0.0);
}

double GetBrokerMinStopDistance()
{
   double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long   stopLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return((stopLevel + 2) * point);
}

//+------------------------------------------------------------------+
//| Visual chart rectangle for the daily session box                 |
//+------------------------------------------------------------------+
void DrawSessionBoxObjects()
{
   string boxName = StringFormat("SRB_Box_Rect_%d", (int)g_box.rangeEnd);
   ObjectDelete(0, boxName);
   if(ObjectCreate(0, boxName, OBJ_RECTANGLE, 0, g_box.rangeStart, g_box.high, g_box.rangeEnd, g_box.low))
   {
      ObjectSetInteger(0, boxName, OBJPROP_COLOR, clrDodgerBlue);
      ObjectSetInteger(0, boxName, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, boxName, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, boxName, OBJPROP_FILL, true);
      ObjectSetInteger(0, boxName, OBJPROP_BACK, true);
      ObjectSetInteger(0, boxName, OBJPROP_SELECTABLE, false);
   }
}

//+------------------------------------------------------------------+
//| On-chart HUD                                                     |
//+------------------------------------------------------------------+
void UpdateChartHUD(const datetime nowServer)
{
   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);

   double boxPips = (g_box.computed && g_pipSize > 0.0 && g_box.high > g_box.low)
                    ? ((g_box.high - g_box.low) / g_pipSize) : 0.0;
   string boxInfo = (!g_box.computed)
                    ? "FORMING..."
                    : (g_box.valid ? StringFormat("%.5f - %.5f (%.1f pips)", g_box.low, g_box.high, boxPips)
                                   : StringFormat("SKIPPED (%s)", g_box.invalidReason));

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.00 [%s] | %s %s | Mode: %s\n"
      "Box (%02d:%02d-%02d:%02d): %s\n"
      "Spread: %.1f pips | Trades Today: %d/%d | Pending: %d | Open: %d\n"
      "Server Time: %s | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period), EnumToString(InpExecMode),
      InpRangeStartHour, InpRangeStartMin, InpRangeEndHour, InpRangeEndMin, boxInfo,
      GetCurrentSpreadPips(), GetTradesToday(), InpMaxTradesPerDay, CountPendingOrders(), CountSymbolPositions(),
      TimeToString(nowServer, TIME_DATE | TIME_MINUTES), dailyPnLPct,
      (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[HALTED]" : "[ACTIVE]"))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
