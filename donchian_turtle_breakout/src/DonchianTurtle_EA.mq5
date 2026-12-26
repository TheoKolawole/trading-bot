//+------------------------------------------------------------------+
//|                                            DonchianTurtle_EA.mq5 |
//|     Donchian / Turtle Channel Breakout (System 1 & System 2)     |
//|                                    Designed for MT5 (Wine / VPS) |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.00"
#property description "Systematic Donchian / Turtle Channel Breakout EA: System 1 (20/10) & System 2 (55/20),"
#property description "winner-skip filter with 55-bar failsafe, N (ATR-20) unit sizing, controlled pyramiding,"
#property description "server-side Donchian trailing stops, macro EMA/ADX/volatility filters, and demo lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_TURTLE_SYSTEM
{
   TURTLE_SYS1_20_10 = 0, // System 1: 20-Bar Entry / 10-Bar Exit (+ 55-Bar Failsafe)
   TURTLE_SYS2_55_20 = 1, // System 2: 55-Bar Entry / 20-Bar Exit (Macro Trend)
   TURTLE_CUSTOM     = 2  // Custom Entry / Exit Donchian Periods
};

enum ENUM_TURTLE_EXEC
{
   TURTLE_EXEC_BAR_CLOSE = 0, // Closed-Candle Breakout Outside Channel (Anti-Wick)
   TURTLE_EXEC_INTRABAR  = 1  // Classic Intrabar Touch of Completed N-Bar Channel
};

enum ENUM_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Unit at 2N Stop)
   LOT_FIXED        = 1  // Fixed Lot Size per Unit
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Donchian / Turtle System Configuration ==="
input ENUM_TURTLE_SYSTEM InpSystemMode               = TURTLE_SYS1_20_10;     // Turtle System Preset
input ENUM_TURTLE_EXEC   InpExecMode                 = TURTLE_EXEC_BAR_CLOSE; // Breakout Trigger Timing
input int                InpCustomEntryPeriod        = 20;                    // Custom Entry Donchian Period
input int                InpCustomExitPeriod         = 10;                    // Custom Exit Donchian Period
input int                InpFailsafePeriod           = 55;                    // System 1 Failsafe Breakout Period
input bool               InpUseSys1WinnerSkip        = false;                 // System 1: Skip Next 20-Bar Signal After Winner
input int                InpSkipResetBars            = 45;                    // Max Bars Before Winner-Skip Auto-Resets
input double             InpBreakoutBufferPips       = 1.5;                   // Entry Breakout Buffer Beyond Channel (Pips)
input double             InpExitBufferPips           = 1.0;                   // Exit Channel Buffer (Pips)
input bool               InpRequireFreshBreak        = true;                  // Bar-Close Mode: Require Prior Close Inside Channel

input group "=== 2. Volatility (N), Stops, Targets & Pyramiding ==="
input int                InpATRPeriod                = 20;                    // Turtle Volatility (N) ATR Period
input double             InpStopATRMult              = 2.0;                   // Initial Hard Stop Distance (x N)
input double             InpTPATRMult                = 0.0;                   // Take Profit (x N, 0 = Pure Donchian Channel Ride)
input bool               InpTrailHardSLToExitChannel = true;                  // Trail Server-Side SL Along Exit Donchian Channel
input bool               InpExitOnCloseOutside       = true;                  // Close All Units on Bar Close Beyond Exit Channel
input int                InpMaxUnits                 = 1;                     // Max Pyramid Units on This Symbol (1-4)
input double             InpPyramidStepATR           = 0.5;                   // Add Next Unit Every +X * N in Profit
input bool               InpSyncPyramidStops         = true;                  // Tighten Earlier Units' SL to Newest Unit's 2N Stop

input group "=== 3. Anti-Fakeout Regime & Volatility Filters ==="
input bool               InpUseMacroMAFilter         = true;                  // Filter Breakouts by Macro Trend MA
input ENUM_TIMEFRAMES    InpMacroMATF                = PERIOD_CURRENT;        // Macro Trend MA Timeframe
input int                InpMacroMAPeriod            = 200;                   // Macro Trend MA Period
input ENUM_MA_METHOD     InpMacroMAMethod            = MODE_EMA;              // Macro Trend MA Method
input bool               InpMacroUseH4EMA            = false;                 // Also Require H4 EMA20 > EMA50 & H4 Close > EMA50
input bool               InpUseADXFilter             = true;                  // Require ADX Momentum on Breakout
input int                InpADXPeriod                = 14;                    // ADX Period
input double             InpMinADX                   = 20.0;                  // Minimum ADX
input bool               InpRequireRisingADX         = false;                 // Also Require ADX[1] > ADX[2]
input bool               InpUseATRExpansion          = true;                  // Require Expanding Volatility (ATR > Baseline)
input int                InpATRBaselineBars          = 25;                    // ATR Baseline Averaging Window (Bars)
input double             InpMinATRRatio              = 1.00;                  // Minimum Current ATR / Baseline ATR Ratio
input bool               InpUseATRCompression        = false;                 // Require Volatility Compression Before Breakout (ATR[2]/Avg)
input double             InpMaxATRCompressionRatio   = 0.90;                  // Max Prior ATR[2] / Baseline ATR Ratio
input double             InpMinBreakoutBodyATR       = 0.25;                  // Bar-Close Mode: Min Breakout Body (x N, 0 = Off)
input int                InpCooldownBars             = 3;                     // Min Bars After Full Exit Before Re-Entry

input group "=== 4. Position Sizing & Portfolio Risk Controls ==="
input ENUM_LOT_MODE      InpLotMode                  = LOT_RISK_PERCENT;      // Position Sizing Mode
input double             InpRiskPercent              = 0.75;                  // Equity Risk Per Unit (%)
input double             InpFixedLots                = 0.01;                  // Fixed Lots Per Unit
input double             InpMaxLotSize               = 3.0;                   // Max Lot Size Per Unit
input double             InpMaxSpreadPips            = 2.5;                   // Max Allowed Spread (Pips, 0 = Off)
input double             InpMaxSpreadToSLPct         = 12.0;                  // Max Spread as % of 2N Stop Distance (0 = Off)
input int                InpMaxPortfolioUnits        = 8;                     // Max Open Units Across All Pairs (This Magic)
input double             InpMaxDailyLossPct          = 3.0;                   // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong              InpMaxSlippagePoints        = 20;                    // Max Slippage (Points)

input group "=== 5. Session, Visuals & Safety Guards ==="
input bool               InpUseSessionFilter         = false;                 // Restrict Initial Breakouts to Session Hours
input int                InpSessionStartHour         = 6;                     // Session Start Hour (0-23, Server Time)
input int                InpSessionEndHour           = 20;                    // Session End Hour (0-23, Server Time)
input bool               InpAvoidFridayLateEntry     = true;                  // Block New Entries Late Friday
input int                InpFridayCutoffHour         = 18;                    // Friday Cutoff Hour (Server Time)
input bool               InpDrawChannels             = true;                  // Draw Donchian Entry & Exit Channels on Chart
input bool               InpAllowLiveTrading         = false;                 // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber              = 720200;                // EA Magic Number
input string             InpTradeComment             = "Turtle_Donchian";     // Order Comment
input bool               InpShowChartHUD             = true;                  // Display Status HUD on Chart
input string             InpTesterEquityFile         = "";                    // Strategy Tester Equity CSV (15m Bucket)

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade   g_trade;
int      g_hATR     = INVALID_HANDLE;
int      g_hADX     = INVALID_HANDLE;
int      g_hMacroMA = INVALID_HANDLE;
int      g_hH4Fast  = INVALID_HANDLE;
int      g_hH4Slow  = INVALID_HANDLE;

int      g_entryPeriod = 20;
int      g_exitPeriod  = 10;

datetime g_lastBarTime         = 0;
datetime g_lastHudTime         = 0;
datetime g_lastExitBarTime     = 0;
datetime g_lastIntrabarTryBar  = 0;
datetime g_skippedWinnerDealTs = 0;
double   g_lastN               = 0.0;
double   g_pipSize             = 0.0;
bool     g_dailyHalted         = false;
int      g_eqCsvHandle         = INVALID_HANDLE;
datetime g_lastEqBucket        = 0;
datetime g_marketClosedRetryAt = 0;
datetime g_lastMarketClosedLog = 0;
string   g_pendingExitReason   = "";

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

   if(InpSystemMode == TURTLE_SYS1_20_10)
   {
      g_entryPeriod = 20;
      g_exitPeriod  = 10;
   }
   else if(InpSystemMode == TURTLE_SYS2_55_20)
   {
      g_entryPeriod = 55;
      g_exitPeriod  = 20;
   }
   else
   {
      g_entryPeriod = InpCustomEntryPeriod;
      g_exitPeriod  = InpCustomExitPeriod;
   }

   if(g_entryPeriod < 5 || g_exitPeriod < 2 || g_exitPeriod >= g_entryPeriod)
   {
      Print("[CONFIG ERROR] Require 2 <= ExitPeriod < EntryPeriod and EntryPeriod >= 5.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpFailsafePeriod < g_entryPeriod)
   {
      Print("[CONFIG ERROR] InpFailsafePeriod must be >= EntryPeriod.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0 || InpStopATRMult <= 0.0 || InpTPATRMult < 0.0)
   {
      Print("[CONFIG ERROR] InpATRPeriod and InpStopATRMult must be > 0, InpTPATRMult >= 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxUnits < 1 || InpMaxUnits > 4 || InpPyramidStepATR <= 0.0)
   {
      Print("[CONFIG ERROR] InpMaxUnits must be in [1..4] and InpPyramidStepATR > 0.");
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

   g_pipSize = BotBridge_PipSize(_Symbol);

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   g_hATR     = iATR(_Symbol, _Period, InpATRPeriod);
   g_hADX     = iADX(_Symbol, _Period, InpADXPeriod);
   g_hMacroMA = iMA(_Symbol, InpMacroMATF, InpMacroMAPeriod, 0, InpMacroMAMethod, PRICE_CLOSE);
   if(InpMacroUseH4EMA)
   {
      g_hH4Fast = iMA(_Symbol, PERIOD_H4, 20, 0, MODE_EMA, PRICE_CLOSE);
      g_hH4Slow = iMA(_Symbol, PERIOD_H4, 50, 0, MODE_EMA, PRICE_CLOSE);
   }

   if(g_hATR == INVALID_HANDLE || g_hADX == INVALID_HANDLE || g_hMacroMA == INVALID_HANDLE ||
      (InpMacroUseH4EMA && (g_hH4Fast == INVALID_HANDLE || g_hH4Slow == INVALID_HANDLE)))
   {
      PrintFormat("[INIT ERROR] Failed to create indicator handles. LastError=%d", GetLastError());
      ReleaseIndicators();
      return(INIT_FAILED);
   }

   g_eqCsvHandle         = INVALID_HANDLE;
   g_lastEqBucket        = 0;
   g_marketClosedRetryAt = 0;
   g_lastMarketClosedLog = 0;
   g_pendingExitReason   = "";
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   g_lastBarTime = iTime(_Symbol, _Period, 0);

   PrintFormat("[INIT OK] %s v1.00 on %s (%s) | Channel=%d/%d | Exec=%s | MaxUnits=%d | Stop=%.1fN | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period),
               g_entryPeriod, g_exitPeriod, EnumToString(InpExecMode),
               InpMaxUnits, InpStopATRMult, InpMagicNumber);
   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, GetCurrentSpreadPips(), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                          StringFormat("%s | Ch=%d/%d | Exec=%s | MaxUnits=%d | Risk=%.2f%%",
                                       InpTradeComment, g_entryPeriod, g_exitPeriod, EnumToString(InpExecMode),
                                       InpMaxUnits, InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"system_mode\":\"%s\",\"entry_period\":%d,\"exit_period\":%d,"
                                       "\"exec_mode\":\"%s\",\"max_units\":%d,\"stop_atr_mult\":%.2f,\"pyramid_step_atr\":%.2f,"
                                       "\"sys1_winner_skip\":%s,\"risk_pct\":%.2f,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpSystemMode),
                                       g_entryPeriod, g_exitPeriod, EnumToString(InpExecMode), InpMaxUnits,
                                       InpStopATRMult, InpPyramidStepATR, BotBridge_JsonBool(InpUseSys1WinnerSkip),
                                       InpRiskPercent, InpMaxDailyLossPct));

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
      ObjectsDeleteAll(0, "Turtle_Ch_");
      Comment("");
   }
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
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
      BotBridge_LogOrderError(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period, dirStr,
                              rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                              reqPrice, lots, sl, tp, opTag);
}

void ReleaseIndicators()
{
   if(g_hATR     != INVALID_HANDLE) { IndicatorRelease(g_hATR);     g_hATR     = INVALID_HANDLE; }
   if(g_hADX     != INVALID_HANDLE) { IndicatorRelease(g_hADX);     g_hADX     = INVALID_HANDLE; }
   if(g_hMacroMA != INVALID_HANDLE) { IndicatorRelease(g_hMacroMA); g_hMacroMA = INVALID_HANDLE; }
   if(g_hH4Fast  != INVALID_HANDLE) { IndicatorRelease(g_hH4Fast);  g_hH4Fast  = INVALID_HANDLE; }
   if(g_hH4Slow  != INVALID_HANDLE) { IndicatorRelease(g_hH4Slow);  g_hH4Slow  = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   RecordTesterEquityIfNewBucket();

   int minBars = MathMax(InpFailsafePeriod, g_entryPeriod) + InpATRBaselineBars + 10;
   if(Bars(_Symbol, _Period) < minBars)
      return;

   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == 0)
      return;

   // 0. Retry deferred exit close if prior attempt hit market-closed / stale quote
   if(StringLen(g_pendingExitReason) > 0)
   {
      int tmpDir = 0;
      if(GetOpenUnitsInfo(tmpDir) == 0)
         g_pendingExitReason = "";
      else if(CloseAllUnits(g_pendingExitReason))
      {
         g_pendingExitReason = "";
         g_lastExitBarTime = currentBarTime;
      }
   }

   // 1. Check Pyramid Scaling on open trend positions (+0.5N increments)
   if(InpMaxUnits > 1 && !BotBridge_IsPaused(InpMagicNumber))
      CheckPyramidAddOn();

   // 2. Classic Intrabar Channel Touch Entry (if TURTLE_EXEC_INTRABAR)
   if(InpExecMode == TURTLE_EXEC_INTRABAR && g_lastIntrabarTryBar != currentBarTime && !BotBridge_IsPaused(InpMagicNumber))
      EvaluateIntrabarBreakout(currentBarTime);

   // 3. New closed bar processing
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
      datetime nowLocal = TimeLocal();
      if(nowLocal - g_lastHudTime >= 5)
      {
         g_lastHudTime = nowLocal;
         UpdateChartHUD();
      }
   }

   if(BotBridge_IsLiveRuntime())
      BotBridge_Heartbeat(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                          (g_dailyHalted ? "HALTED" : "ACTIVE"), InpTradeComment,
                          GetCurrentSpreadPips(), g_lastN);
}

//+------------------------------------------------------------------+
//| Executed once per newly closed candle                            |
//+------------------------------------------------------------------+
void OnNewBar()
{
   int copyLen = MathMax(InpATRBaselineBars + 4, 6);
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, copyLen, atrBuf) < copyLen || atrBuf[1] <= 0.0)
      return;
   g_lastN = atrBuf[1];

   // 1. Manage open units: Donchian Exit Channel close & server-side SL trailing
   int openDir   = 0;
   int openUnits = GetOpenUnitsInfo(openDir);

   if(openUnits > 0)
   {
      double exitBufDist = InpExitBufferPips * g_pipSize;

      // 1a. Close on closed candle breaking prior M-bar exit channel [2 .. exitPeriod+1]
      if(InpExitOnCloseOutside)
      {
         double close1    = iClose(_Symbol, _Period, 1);
         double priorLow  = GetLowestLow(2, g_exitPeriod);
         double priorHigh = GetHighestHigh(2, g_exitPeriod);

         if(openDir > 0 && priorLow > 0.0 && close1 < (priorLow - exitBufDist))
         {
            if(CloseAllUnits("Closed below Donchian exit channel"))
            {
               g_lastExitBarTime   = g_lastBarTime;
               g_pendingExitReason = "";
               openUnits = 0;
            }
            else
            {
               g_pendingExitReason = "Closed below Donchian exit channel";
               openUnits = GetOpenUnitsInfo(openDir);
            }
         }
         else if(openDir < 0 && priorHigh > 0.0 && close1 > (priorHigh + exitBufDist))
         {
            if(CloseAllUnits("Closed above Donchian exit channel"))
            {
               g_lastExitBarTime   = g_lastBarTime;
               g_pendingExitReason = "";
               openUnits = 0;
            }
            else
            {
               g_pendingExitReason = "Closed above Donchian exit channel";
               openUnits = GetOpenUnitsInfo(openDir);
            }
         }
      }

      // 1b. Trail server-side Stop Loss along completed M-bar exit channel [1 .. exitPeriod]
      if(openUnits > 0 && InpTrailHardSLToExitChannel)
         TrailStopsToExitChannel(openDir);
   }

   if(InpDrawChannels && !MQLInfoInteger(MQL_OPTIMIZATION))
      DrawDonchianChannelLines();

   // 2. Closed-Candle Initial Breakout Entry (when flat on this symbol)
   if(InpExecMode != TURTLE_EXEC_BAR_CLOSE || openUnits > 0)
      return;

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   if(!CanOpenInitialUnit())
      return;

   double open1  = iOpen(_Symbol, _Period, 1);
   double close1 = iClose(_Symbol, _Period, 1);
   double close2 = iClose(_Symbol, _Period, 2);
   if(open1 <= 0.0 || close1 <= 0.0)
      return;

   // Prior N-bar Donchian channel [2 .. g_entryPeriod + 1] (zero lookahead!)
   double entryHigh = GetHighestHigh(2, g_entryPeriod);
   double entryLow  = GetLowestLow(2, g_entryPeriod);
   if(entryHigh <= 0.0 || entryLow <= 0.0)
      return;

   double bufDist      = InpBreakoutBufferPips * g_pipSize;
   double upperTrigger = entryHigh + bufDist;
   double lowerTrigger = entryLow  - bufDist;

   int signal = 0;
   if(close1 > upperTrigger && close1 > open1 && (!InpRequireFreshBreak || close2 <= upperTrigger))
      signal = 1;
   else if(close1 < lowerTrigger && close1 < open1 && (!InpRequireFreshBreak || close2 >= lowerTrigger))
      signal = -1;

   if(signal == 0)
      return;

   // Minimum candle body filter
   if(InpMinBreakoutBodyATR > 0.0 && MathAbs(close1 - open1) < g_lastN * InpMinBreakoutBodyATR)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                  "BREAKOUT_BODY_WEAK", StringFormat("%s body=%.2fx N < %.2f", (signal > 0 ? "BUY" : "SELL"), MathAbs(close1 - open1) / g_lastN, InpMinBreakoutBodyATR));
      return;
   }

   // System 1 Winner-Skip check (overridden if bar [1] also breaks 55-bar Failsafe channel!)
   double fsHigh = GetHighestHigh(2, InpFailsafePeriod);
   double fsLow  = GetLowestLow(2, InpFailsafePeriod);
   bool isFailsafe = (signal > 0 && fsHigh > 0.0 && close1 > fsHigh + bufDist) ||
                     (signal < 0 && fsLow  > 0.0 && close1 < fsLow  - bufDist);

   if(ShouldSkipSys1WinnerSignal(isFailsafe))
      return;

   // Regime, ADX, and Volatility Expansion filters
   if(!CheckRegimeAndVolatilityFilters(signal, close1, atrBuf))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                  "REGIME_OR_VOLATILITY_FILTER", (signal > 0 ? "BUY" : "SELL"));
      return;
   }

   SubmitUnitOrder(signal, g_lastN, isFailsafe ? "Unit1_FailsafeClose" : "Unit1_CloseBreak");
}

//+------------------------------------------------------------------+
//| Classic Intrabar Touch Breakout Evaluation                       |
//+------------------------------------------------------------------+
void EvaluateIntrabarBreakout(const datetime currentBarTime)
{
   int openDir = 0;
   if(GetOpenUnitsInfo(openDir) > 0)
      return;

   if(!CanOpenInitialUnit())
      return;

   int copyLen = MathMax(InpATRBaselineBars + 4, 6);
   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   if(CopyBuffer(g_hATR, 0, 0, copyLen, atrBuf) < copyLen || atrBuf[1] <= 0.0)
      return;
   g_lastN = atrBuf[1];

   // Completed N-bar channel [1 .. g_entryPeriod]
   double entryHigh = GetHighestHigh(1, g_entryPeriod);
   double entryLow  = GetLowestLow(1, g_entryPeriod);
   if(entryHigh <= 0.0 || entryLow <= 0.0)
      return;

   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double bufDist = InpBreakoutBufferPips * g_pipSize;

   int signal = 0;
   if(ask > entryHigh + bufDist)      signal = 1;
   else if(bid < entryLow - bufDist)  signal = -1;
   if(signal == 0)
      return;

   g_lastIntrabarTryBar = currentBarTime; // At most one initial attempt per bar

   double fsHigh = GetHighestHigh(1, InpFailsafePeriod);
   double fsLow  = GetLowestLow(1, InpFailsafePeriod);
   bool isFailsafe = (signal > 0 && fsHigh > 0.0 && ask > fsHigh + bufDist) ||
                     (signal < 0 && fsLow  > 0.0 && bid < fsLow  - bufDist);

   if(ShouldSkipSys1WinnerSignal(isFailsafe))
      return;

   double refPrice = (signal > 0) ? ask : bid;
   if(!CheckRegimeAndVolatilityFilters(signal, refPrice, atrBuf))
      return;

   SubmitUnitOrder(signal, g_lastN, "Unit1_TouchBreak");
}

//+------------------------------------------------------------------+
//| Controlled Turtle Pyramiding (+0.5N increments up to MaxUnits)   |
//+------------------------------------------------------------------+
void CheckPyramidAddOn()
{
   int openDir   = 0;
   int openUnits = GetOpenUnitsInfo(openDir);
   if(openUnits <= 0 || openUnits >= InpMaxUnits)
      return;

   if(InpMaxPortfolioUnits > 0 && CountPortfolioPositions() >= InpMaxPortfolioUnits)
      return;
   if(!IsSymbolTradeReady())
      return;
   if(InpAvoidFridayLateEntry)
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      if(dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
         return;
   }

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      return;
   }

   if(g_lastN <= 0.0)
   {
      double atrBuf[];
      ArraySetAsSeries(atrBuf, true);
      if(CopyBuffer(g_hATR, 0, 0, 3, atrBuf) >= 2)
         g_lastN = atrBuf[1];
   }
   if(g_lastN <= 0.0)
      return;

   // Find most extreme entry price among currently open units
   double anchorEntry = (openDir > 0) ? -DBL_MAX : DBL_MAX;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      if(openDir > 0 && op > anchorEntry) anchorEntry = op;
      if(openDir < 0 && op < anchorEntry) anchorEntry = op;
   }

   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double stepReq = g_lastN * InpPyramidStepATR;

   bool triggerAdd = (openDir > 0 && ask >= anchorEntry + stepReq) ||
                     (openDir < 0 && bid <= anchorEntry - stepReq);
   if(!triggerAdd)
      return;

   double newSLPrice = 0.0;
   string tag = StringFormat("Unit%d_Pyramid", openUnits + 1);
   if(SubmitUnitOrderWithOutSL(openDir, g_lastN, tag, newSLPrice) && InpSyncPyramidStops && newSLPrice > 0.0)
      SynchronizeUnitStops(openDir, newSLPrice);
}

//+------------------------------------------------------------------+
//| Tighten earlier pyramid units' SL to newest unit's 2N stop       |
//+------------------------------------------------------------------+
void SynchronizeUnitStops(const int dir, const double targetSL)
{
   if(!IsSymbolTradeReady())
      return;

   int    digits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop = GetBrokerMinStopDistance();
   double freeze  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double normSL  = NormalizeDouble(targetSL, digits);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);

      if(dir > 0)
      {
         if(normSL > curSL + _Point && (bid - normSL) >= minStop && (curSL == 0.0 || MathAbs(bid - curSL) > freeze))
         {
            if(g_trade.PositionModify(ticket, normSL, curTP))
               BotBridge_LogTradeManage("PYRAMID_STOPS_SYNCED", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                        ticket, "BUY", StringFormat("Synced SL %.*f -> %.*f", digits, curSL, digits, normSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f}", ticket, digits, curSL, digits, normSL));
            else
            {
               HandleTradeFailure("PYR_SYNC_SL", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
      else
      {
         if((curSL == 0.0 || normSL < curSL - _Point) && (normSL - ask) >= minStop &&
            (curSL == 0.0 || MathAbs(curSL - ask) > freeze))
         {
            if(g_trade.PositionModify(ticket, normSL, curTP))
               BotBridge_LogTradeManage("PYRAMID_STOPS_SYNCED", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                        ticket, "SELL", StringFormat("Synced SL %.*f -> %.*f", digits, curSL, digits, normSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f}", ticket, digits, curSL, digits, normSL));
            else
            {
               HandleTradeFailure("PYR_SYNC_SL", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Trail server-side Stop Loss along completed Exit Donchian Channel|
//+------------------------------------------------------------------+
void TrailStopsToExitChannel(const int dir)
{
   if(!IsSymbolTradeReady())
      return;

   int    digits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop = GetBrokerMinStopDistance();
   double freeze  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double bufDist = InpExitBufferPips * g_pipSize;

   double rawChannelSL = (dir > 0) ? (GetLowestLow(1, g_exitPeriod) - bufDist)
                                   : (GetHighestHigh(1, g_exitPeriod) + bufDist);
   if(rawChannelSL <= 0.0)
      return;

   double normSL = NormalizeDouble(rawChannelSL, digits);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);

      if(dir > 0)
      {
         if(normSL > curSL + _Point && (bid - normSL) >= minStop && (curSL == 0.0 || MathAbs(bid - curSL) > freeze))
         {
            if(g_trade.PositionModify(ticket, normSL, curTP))
               BotBridge_LogTradeManage("TRADE_TRAIL_MOVED", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                        ticket, "BUY", StringFormat("Donchian exit SL %.*f -> %.*f", digits, curSL, digits, normSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"exit_period\":%d}",
                                                     ticket, digits, curSL, digits, normSL, g_exitPeriod));
            else
            {
               HandleTradeFailure("TURTLE_TRAIL", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
      else
      {
         if((curSL == 0.0 || normSL < curSL - _Point) && (normSL - ask) >= minStop &&
            (curSL == 0.0 || MathAbs(curSL - ask) > freeze))
         {
            if(g_trade.PositionModify(ticket, normSL, curTP))
               BotBridge_LogTradeManage("TRADE_TRAIL_MOVED", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                        ticket, "SELL", StringFormat("Donchian exit SL %.*f -> %.*f", digits, curSL, digits, normSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"exit_period\":%d}",
                                                     ticket, digits, curSL, digits, normSL, g_exitPeriod));
            else
            {
               HandleTradeFailure("TURTLE_TRAIL", g_trade.ResultRetcode());
               if(TimeCurrent() < g_marketClosedRetryAt)
                  return;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Authentic System 1 Winner-Skip Filter (with deadlock protection) |
//+------------------------------------------------------------------+
bool ShouldSkipSys1WinnerSignal(const bool isFailsafeBreakout)
{
   if(InpSystemMode != TURTLE_SYS1_20_10 || !InpUseSys1WinnerSkip || isFailsafeBreakout)
      return(false);

   datetime lastOutTime = 0;
   double   lastNetPnL  = 0.0;
   if(!GetLastClosedBurstPnL(lastOutTime, lastNetPnL))
      return(false);

   if(lastNetPnL <= 0.0)
      return(false);

   // Already skipped one signal for this winning trade -> allow subsequent breakouts
   if(g_skippedWinnerDealTs == lastOutTime)
      return(false);

   // Auto-reset if too many bars elapsed since that winner closed
   if(InpSkipResetBars > 0 && lastOutTime > 0)
   {
      int barsElapsed = Bars(_Symbol, _Period, lastOutTime, TimeCurrent());
      if(barsElapsed > InpSkipResetBars)
         return(false);
   }

   g_skippedWinnerDealTs = lastOutTime;
   PrintFormat("[SYS1 SKIP] Skipping 1st 20-bar breakout after profitable trade (+%.2f). 55-bar failsafe remains active.", lastNetPnL);
   BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                               "SYS1_WINNER_SKIP", StringFormat("Prior win +%.2f", lastNetPnL),
                               StringFormat("{\"prior_net_pnl\":%.2f}", lastNetPnL));
   return(true);
}

//+------------------------------------------------------------------+
//| Inspect net profit of the most recent closed position/pyramid    |
//+------------------------------------------------------------------+
bool GetLastClosedBurstPnL(datetime &outTime, double &outNetPnL)
{
   outTime   = 0;
   outNetPnL = 0.0;

   datetime lookback = TimeCurrent() - 86400 * 180;
   if(lookback < 0) lookback = 0;
   if(!HistorySelect(lookback, TimeCurrent()))
      return(false);

   int total = HistoryDealsTotal();
   for(int i = total - 1; i >= 0; i--)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY)
         continue;

      datetime t = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
      if(outTime == 0)
         outTime = t;

      // Aggregate deals closing within 120s of the exit burst (covers multi-unit pyramid closes)
      if(MathAbs((long)(outTime - t)) <= 120)
      {
         outNetPnL += HistoryDealGetDouble(d, DEAL_PROFIT)
                    + HistoryDealGetDouble(d, DEAL_SWAP)
                    + HistoryDealGetDouble(d, DEAL_COMMISSION);
      }
      else
      {
         break;
      }
   }
   return(outTime > 0);
}

//+------------------------------------------------------------------+
//| Macro Trend MA, ADX, and ATR Volatility Expansion checks         |
//+------------------------------------------------------------------+
bool CheckRegimeAndVolatilityFilters(const int signal, const double refPrice, const double &atrBuf[])
{
   if(InpUseMacroMAFilter)
   {
      if(Bars(_Symbol, InpMacroMATF) < InpMacroMAPeriod + 3)
         return(false);
      double maBuf[];
      ArraySetAsSeries(maBuf, true);
      if(CopyBuffer(g_hMacroMA, 0, 0, 3, maBuf) < 2 || maBuf[1] <= 0.0)
         return(false);
      if(signal > 0 && refPrice <= maBuf[1]) return(false);
      if(signal < 0 && refPrice >= maBuf[1]) return(false);
   }

   if(InpMacroUseH4EMA)
   {
      if(Bars(_Symbol, PERIOD_H4) < 55)
         return(false);
      double h4Fast[], h4Slow[];
      ArraySetAsSeries(h4Fast, true);
      ArraySetAsSeries(h4Slow, true);
      if(CopyBuffer(g_hH4Fast, 0, 0, 3, h4Fast) < 2 || CopyBuffer(g_hH4Slow, 0, 0, 3, h4Slow) < 2)
         return(false);
      double h4Close1 = iClose(_Symbol, PERIOD_H4, 1);
      if(h4Close1 <= 0.0 || h4Fast[1] <= 0.0 || h4Slow[1] <= 0.0)
         return(false);
      if(signal > 0 && (h4Fast[1] <= h4Slow[1] || h4Close1 <= h4Slow[1])) return(false);
      if(signal < 0 && (h4Fast[1] >= h4Slow[1] || h4Close1 >= h4Slow[1])) return(false);
   }

   if(InpUseADXFilter)
   {
      double adxBuf[];
      ArraySetAsSeries(adxBuf, true);
      if(CopyBuffer(g_hADX, 0, 0, 4, adxBuf) < 3)
         return(false);
      if(adxBuf[1] < InpMinADX)
         return(false);
      if(InpRequireRisingADX && adxBuf[1] <= adxBuf[2])
         return(false);
   }

   if(InpUseATRExpansion && InpATRBaselineBars > 1)
   {
      double sumATR = 0.0;
      for(int i = 1; i <= InpATRBaselineBars; i++)
         sumATR += atrBuf[i];
      double avgATR = sumATR / InpATRBaselineBars;
      if(avgATR > 0.0 && (atrBuf[1] / avgATR) < InpMinATRRatio)
         return(false);
   }

   if(InpUseATRCompression && InpATRBaselineBars > 1 && ArraySize(atrBuf) > InpATRBaselineBars + 1)
   {
      double sumPriorATR = 0.0;
      for(int i = 2; i <= InpATRBaselineBars + 1; i++)
         sumPriorATR += atrBuf[i];
      double avgPriorATR = sumPriorATR / InpATRBaselineBars;
      if(avgPriorATR > 0.0 && (atrBuf[2] / avgPriorATR) > InpMaxATRCompressionRatio)
         return(false);
   }

   return(true);
}

//+------------------------------------------------------------------+
//| Pre-entry safety, cooldown, session, and circuit-breaker checks  |
//+------------------------------------------------------------------+
bool CanOpenInitialUnit()
{
   if(!IsSymbolTradeReady())
      return(false);

   if(InpMaxPortfolioUnits > 0 && CountPortfolioPositions() >= InpMaxPortfolioUnits)
      return(false);

   if(InpCooldownBars > 0 && g_lastExitBarTime > 0)
   {
      int barsSince = Bars(_Symbol, _Period, g_lastExitBarTime, iTime(_Symbol, _Period, 0)) - 1;
      if(barsSince < InpCooldownBars)
         return(false);
   }

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return(false);

   if(InpUseSessionFilter)
   {
      bool inSess = (InpSessionStartHour <= InpSessionEndHour)
                    ? (dt.hour >= InpSessionStartHour && dt.hour < InpSessionEndHour)
                    : (dt.hour >= InpSessionStartHour || dt.hour < InpSessionEndHour);
      if(!inSess) return(false);
   }

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      BotBridge_LogRiskGuard(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f}", dailyPnLPct, InpMaxDailyLossPct));
      return(false);
   }
   g_dailyHalted = false;
   return(true);
}

//+------------------------------------------------------------------+
//| Submit single Turtle unit with 2N Stop Loss                      |
//+------------------------------------------------------------------+
bool SubmitUnitOrder(const int signal, const double nVal, const string unitTag)
{
   double dummySL = 0.0;
   return(SubmitUnitOrderWithOutSL(signal, nVal, unitTag, dummySL));
}

bool SubmitUnitOrderWithOutSL(const int signal, const double nVal, const string unitTag, double &outSLPrice)
{
   outSLPrice = 0.0;
   if(nVal <= 0.0) return(false);
   if(!IsSymbolTradeReady()) return(false);

   double minStop = GetBrokerMinStopDistance();
   double slDist  = MathMax(nVal * InpStopATRMult, minStop);
   double tpDist  = (InpTPATRMult > 0.0) ? MathMax(nVal * InpTPATRMult, minStop) : 0.0;

   // Spread & Spread-to-SL guard
   double spreadPips = GetCurrentSpreadPips();
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                  "SPREAD_TOO_WIDE", StringFormat("%.2fp > %.2fp (%s)", spreadPips, InpMaxSpreadPips, unitTag));
      return(false);
   }
   double slPips = (g_pipSize > 0.0) ? (slDist / g_pipSize) : 0.0;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0 && ((spreadPips / slPips) * 100.0 > InpMaxSpreadToSLPct))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                  "SPREAD_SL_RATIO", StringFormat("%.1f%% > %.1f%% (%s)", (spreadPips / slPips) * 100.0, InpMaxSpreadToSLPct, unitTag));
      return(false);
   }

   double lots = CalculateLotSize(slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period, "LOT_SIZE_ZERO", unitTag);
      return(false);
   }

   int    digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask    = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return(false);

   ENUM_ORDER_TYPE orderType  = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double          entryPrice = (signal > 0) ? ask : bid;

   double marginReq = 0.0;
   if(!OrderCalcMargin(orderType, _Symbol, lots, entryPrice, marginReq))
      return(false);
   if(marginReq > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                  "MARGIN_INSUFFICIENT", StringFormat("need=%.2f free=%.2f (%s)", marginReq, AccountInfoDouble(ACCOUNT_MARGIN_FREE), unitTag));
      return(false);
   }

   outSLPrice     = (signal > 0) ? NormalizeDouble(entryPrice - slDist, digits)
                                 : NormalizeDouble(entryPrice + slDist, digits);
   double tpPrice = (tpDist > 0.0)
                    ? ((signal > 0) ? NormalizeDouble(entryPrice + tpDist, digits)
                                    : NormalizeDouble(entryPrice - tpDist, digits))
                    : 0.0;

   string comment = InpTradeComment + "_" + unitTag;
   bool ok = (signal > 0)
             ? g_trade.Buy(lots, _Symbol, ask, outSLPrice, tpPrice, comment)
             : g_trade.Sell(lots, _Symbol, bid, outSLPrice, tpPrice, comment);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      bool isPyr = (StringFind(unitTag, "Pyramid") >= 0);
      PrintFormat("[TURTLE OK] %s %.2f %s @ %.5f | SL=%.5f | TP=%.5f | N=%.5f (%s)",
                  (signal > 0 ? "BUY" : "SELL"), lots, _Symbol, fillP, outSLPrice, tpPrice, nVal, unitTag);
      string featJson = StringFormat(
         "{\"strategy_family\":\"DonchianTurtle\",\"system_mode\":\"%s\",\"exec_mode\":\"%s\","
         "\"unit_tag\":\"%s\",\"is_pyramid\":%s,\"entry_period\":%d,\"exit_period\":%d,\"n_atr_pips\":%.2f}",
         EnumToString(InpSystemMode), EnumToString(InpExecMode), BotBridge_JsonEscape(unitTag),
         BotBridge_JsonBool(isPyr), g_entryPeriod, g_exitPeriod, (g_pipSize > 0.0 ? nVal / g_pipSize : 0.0));
      BotBridge_LogTradeOpen(InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period, tk,
                             (signal > 0 ? "BUY" : "SELL"), lots, entryPrice, fillP, outSLPrice, tpPrice,
                             GetCurrentSpreadPips(), nVal, comment, featJson, g_pipSize);
      return(true);
   }

   HandleTradeFailure("TURTLE_OPEN", g_trade.ResultRetcode(), (signal > 0 ? "BUY" : "SELL"),
                      entryPrice, lots, outSLPrice, tpPrice);
   return(false);
}

//+------------------------------------------------------------------+
//| Donchian channel helpers                                         |
//+------------------------------------------------------------------+
double GetHighestHigh(const int startShift, const int count)
{
   int idx = iHighest(_Symbol, _Period, MODE_HIGH, count, startShift);
   return((idx >= 0) ? iHigh(_Symbol, _Period, idx) : 0.0);
}

double GetLowestLow(const int startShift, const int count)
{
   int idx = iLowest(_Symbol, _Period, MODE_LOW, count, startShift);
   return((idx >= 0) ? iLow(_Symbol, _Period, idx) : 0.0);
}

//+------------------------------------------------------------------+
//| Position sizing & accounting helpers                             |
//+------------------------------------------------------------------+
double CalculateLotSize(const double slDistPrice)
{
   double volMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0) return(0.0);

   double rawLots = InpFixedLots;
   if(InpLotMode == LOT_RISK_PERCENT)
   {
      if(slDistPrice <= 0.0) return(0.0);
      double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0) return(0.0);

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

int GetOpenUnitsInfo(int &outDir)
{
   outDir = 0;
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      long pType = PositionGetInteger(POSITION_TYPE);
      outDir = (pType == POSITION_TYPE_BUY) ? 1 : -1;
      count++;
   }
   return(count);
}

bool CloseAllUnits(const string reason)
{
   if(!IsSymbolTradeReady())
      return(false);

   bool allClosed = true;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      string dirStr = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      double vol = PositionGetDouble(POSITION_VOLUME);
      double prof = PositionGetDouble(POSITION_PROFIT);
      if(g_trade.PositionClose(ticket))
      {
         PrintFormat("[TURTLE EXIT] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "DonchianTurtle_EA", _Symbol, _Period,
                                  ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f,\"reason\":\"%s\"}",
                                               ticket, vol, prof, BotBridge_JsonEscape(reason)));
      }
      else
      {
         allClosed = false;
         HandleTradeFailure("TURTLE_CLOSE", g_trade.ResultRetcode());
         if(TimeCurrent() < g_marketClosedRetryAt)
            break;
      }
   }
   int remDir = 0;
   return(allClosed && GetOpenUnitsInfo(remDir) == 0);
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

bool IsDailyLossLimitHit(double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(InpMaxDailyLossPct <= 0.0) return(false);

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime dayStart = StructToTime(dt);

   double realizedToday = 0.0;
   if(HistorySelect(dayStart, TimeCurrent()))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
         {
            realizedToday += HistoryDealGetDouble(d, DEAL_PROFIT)
                           + HistoryDealGetDouble(d, DEAL_SWAP)
                           + HistoryDealGetDouble(d, DEAL_COMMISSION);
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
//| Visual Donchian channel levels on chart                          |
//+------------------------------------------------------------------+
void DrawDonchianChannelLines()
{
   datetime tStart = iTime(_Symbol, _Period, g_entryPeriod);
   datetime tNow   = iTime(_Symbol, _Period, 0);
   if(tStart == 0 || tNow == 0) return;

   double entHi = GetHighestHigh(1, g_entryPeriod);
   double entLo = GetLowestLow(1, g_entryPeriod);
   double exHi  = GetHighestHigh(1, g_exitPeriod);
   double exLo  = GetLowestLow(1, g_exitPeriod);

   DrawLevelSegment("Turtle_Ch_EntryHi", tStart, tNow, entHi, clrLimeGreen, STYLE_SOLID, 2);
   DrawLevelSegment("Turtle_Ch_EntryLo", tStart, tNow, entLo, clrCrimson,   STYLE_SOLID, 2);
   DrawLevelSegment("Turtle_Ch_ExitHi",  tStart, tNow, exHi,  clrGold,      STYLE_DOT,   1);
   DrawLevelSegment("Turtle_Ch_ExitLo",  tStart, tNow, exLo,  clrGold,      STYLE_DOT,   1);
}

void DrawLevelSegment(const string name, const datetime t1, const datetime t2, const double price,
                      const color clr, const ENUM_LINE_STYLE style, const int width)
{
   if(price <= 0.0) return;
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price);
   else
   {
      ObjectMove(0, name, 0, t1, price);
      ObjectMove(0, name, 1, t2, price);
   }
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_STYLE, style);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
}

//+------------------------------------------------------------------+
//| On-chart HUD                                                     |
//+------------------------------------------------------------------+
void UpdateChartHUD()
{
   int openDir = 0;
   int units   = GetOpenUnitsInfo(openDir);
   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);

   double entHi = GetHighestHigh(1, g_entryPeriod);
   double entLo = GetLowestLow(1, g_entryPeriod);
   double exHi  = GetHighestHigh(1, g_exitPeriod);
   double exLo  = GetLowestLow(1, g_exitPeriod);

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.00 [%s] | %s %s | Channel(%d/%d) | %s\n"
      "Entry Hi/Lo: %.5f / %.5f | Exit Hi/Lo: %.5f / %.5f\n"
      "Volatility N(%d): %.1f pips | Spread: %.1f pips | Units: %d/%d (%s)\n"
      "Portfolio Units: %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period), g_entryPeriod, g_exitPeriod, EnumToString(InpExecMode),
      entHi, entLo, exHi, exLo,
      InpATRPeriod, (g_pipSize > 0.0 ? g_lastN / g_pipSize : 0.0), GetCurrentSpreadPips(),
      units, InpMaxUnits, (openDir > 0 ? "LONG" : (openDir < 0 ? "SHORT" : "FLAT")),
      CountPortfolioPositions(), InpMaxPortfolioUnits, dailyPnLPct,
      (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[HALTED]" : "[ACTIVE]"))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
