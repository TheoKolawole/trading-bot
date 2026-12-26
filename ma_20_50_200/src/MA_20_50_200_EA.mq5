//+------------------------------------------------------------------+
//|                                              MA_20_50_200_EA.mq5 |
//|                     Forex 20 / 50 / 200 Moving Average Strategy  |
//|                                    Designed for MT5 (Wine / VPS) |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.10"
#property description "20/50/200 Moving Average EA supporting Crossover, Triple-Alignment, and Pullback-to-MA"
#property description "entries, ADX trend-strength filter, ATR/fixed SL & TP, ATR-scaled trailing, and risk guards."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_ENTRY_MODE
{
   ENTRY_TREND_FILTERED   = 0, // Trend-Filtered Crossover (20/50 cross + Close vs 200 MA)
   ENTRY_TRIPLE_ALIGNMENT = 1, // Triple Alignment (20 > 50 > 200 or 20 < 50 < 200)
   ENTRY_MA_PULLBACK      = 2  // Pullback-to-MA Continuation (20/50/200 stack + pullback rejection)
};

enum ENUM_SLTP_MODE
{
   SLTP_ATR        = 0, // ATR Multiple
   SLTP_FIXED_PIPS = 1  // Fixed Pips
};

enum ENUM_TRAIL_MODE
{
   TRAIL_ATR        = 0, // ATR-Scaled (adapts to M15/H1/H4)
   TRAIL_FIXED_PIPS = 1  // Fixed Pips
};

enum ENUM_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   LOT_FIXED        = 1  // Fixed Lot Size
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== Strategy: 20 / 50 / 200 Moving Averages ==="
input int                InpFastPeriod            = 20;                    // Fast MA Period
input int                InpSlowPeriod            = 50;                    // Slow MA Period
input int                InpTrendPeriod           = 200;                   // Trend Filter MA Period
input ENUM_MA_METHOD     InpMAMethod              = MODE_EMA;              // Moving Average Method
input ENUM_APPLIED_PRICE InpAppliedPrice          = PRICE_CLOSE;           // Applied Price
input ENUM_ENTRY_MODE    InpEntryMode             = ENTRY_MA_PULLBACK;     // Entry Signal Mode
input bool               InpRequireSlowVsTrend    = false;                 // Crossover Mode: Also Require Slow MA vs 200 MA
input bool               InpPullbackUseSlowZone   = false;                 // Pullback Mode: Require Touch of 50 MA (false = 20 MA)
input int                InpPullbackCooldownBars  = 3;                     // Pullback Mode: Min Bars Between Entries
input bool               InpCloseOnOppositeCross  = false;                 // Close Open Trade on Opposite 20/50 Cross

input group "=== Trend Strength Filter (ADX) ==="
input bool               InpUseADXFilter          = true;                  // Enable ADX Trend-Strength Filter
input int                InpADXPeriod             = 14;                    // ADX Period
input double             InpMinADX                = 20.0;                  // Minimum ADX to Allow Entry
input bool               InpRequireDIDirection    = false;                 // Also Require +DI > -DI (Buy) / -DI > +DI (Sell)

input group "=== Stop Loss, Take Profit & ATR Trailing ==="
input ENUM_SLTP_MODE     InpSLTPMode              = SLTP_ATR;              // SL / TP Calculation Mode
input int                InpATRPeriod             = 14;                    // ATR Period (ATR mode)
input double             InpATRMultiplierSL       = 2.0;                   // Stop Loss ATR Multiplier
input double             InpATRMultiplierTP       = 4.0;                   // Take Profit ATR Multiplier
input double             InpFixedSLPips           = 30.0;                  // Fixed Stop Loss (Pips)
input double             InpFixedTPPips           = 60.0;                  // Fixed Take Profit (Pips)
input ENUM_TRAIL_MODE    InpTrailMode             = TRAIL_ATR;             // Break-Even & Trailing Unit Mode
input bool               InpUseBreakEven          = false;                 // Enable Break-Even Stop
input double             InpBreakEvenTriggerATR   = 2.5;                   // Break-Even Trigger (ATR multiple)
input double             InpBreakEvenLockATR      = 0.15;                  // Break-Even Locked Profit (ATR multiple)
input double             InpBreakEvenTriggerPips  = 20.0;                  // Break-Even Trigger (Fixed Pips)
input double             InpBreakEvenLockPips     = 2.0;                   // Break-Even Locked Profit (Fixed Pips)
input bool               InpUseTrailingStop       = false;                 // Enable Trailing Stop
input double             InpTrailStartATR         = 4.0;                   // Trailing Activation Profit (ATR multiple)
input double             InpTrailDistATR          = 1.5;                   // Trailing Stop Distance (ATR multiple)
input double             InpTrailStepATR          = 0.25;                  // Minimum Trail Step (ATR multiple)
input double             InpTrailingStopPips      = 25.0;                  // Trailing Stop Distance (Fixed Pips)
input double             InpTrailingStepPips      = 5.0;                   // Minimum Trail Step (Fixed Pips)

input group "=== Position Sizing & Risk Controls ==="
input ENUM_LOT_MODE      InpLotMode               = LOT_RISK_PERCENT;      // Position Sizing Mode
input double             InpRiskPercent           = 1.0;                   // Risk Per Trade (% Equity)
input double             InpFixedLots             = 0.01;                  // Fixed Lot Size
input double             InpMaxLotSize            = 2.0;                   // Maximum Allowed Lot Size
input double             InpMaxSpreadPips         = 2.5;                   // Maximum Spread Filter (Pips, 0 = Off)
input double             InpMaxDailyLossPct       = 3.0;                   // Daily Loss Circuit Breaker (%, 0 = Off)
input ulong              InpMaxSlippagePoints     = 20;                    // Max Deviation / Slippage (Points)

input group "=== Session & Safety Guards ==="
input bool               InpUseSessionFilter      = false;                 // Enable Trading Hours Filter (Broker Server Time)
input int                InpSessionStartHour      = 7;                     // Session Start Hour (0-23)
input int                InpSessionEndHour        = 20;                    // Session End Hour (0-23)
input bool               InpAvoidFridayLateEntry  = true;                  // Block New Entries Late on Friday
input int                InpFridayCutoffHour      = 19;                    // Friday Cutoff Hour (Broker Server Time)
input bool               InpAllowLiveTrading      = false;                 // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber           = 2050200;               // EA Magic Number
input string             InpTradeComment          = "MA_20_50_200";        // Order Comment
input bool               InpShowChartHUD          = true;                  // Display Status HUD on Chart
input string             InpTesterEquityFile      = "";                    // Strategy Tester Equity CSV (Empty = Off)

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade   g_trade;
int      g_handleFast  = INVALID_HANDLE;
int      g_handleSlow  = INVALID_HANDLE;
int      g_handleTrend = INVALID_HANDLE;
int      g_handleATR   = INVALID_HANDLE;
int      g_handleADX   = INVALID_HANDLE;

datetime g_lastBarTime      = 0;
datetime g_lastHudTime      = 0;
datetime g_lastEntryBarTime = 0;
double   g_lastATR          = 0.0;
double   g_pipSize          = 0.0;
bool     g_dailyHalted      = false;
int      g_eqCsvHandle      = INVALID_HANDLE;
datetime g_lastEqBarTime    = 0;
datetime g_lastOrderFailLog = 0;
datetime g_lastModifyFailLog= 0;
datetime g_lastCloseFailLog = 0;
datetime g_lastClosedBarM15 = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // 1. Demo-first safety check
   long tradeMode = AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(tradeMode == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveTrading)
   {
      Print("[SAFETY BLOCK] Live/Real account detected while InpAllowLiveTrading=false. ",
            "Test on a Demo account first or explicitly set InpAllowLiveTrading=true.");
      return(INIT_FAILED);
   }

   // 2. Validate inputs
   if(InpFastPeriod <= 0 || InpSlowPeriod <= InpFastPeriod || InpTrendPeriod <= InpSlowPeriod)
   {
      Print("[CONFIG ERROR] Require 0 < FastPeriod < SlowPeriod < TrendPeriod.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpATRPeriod <= 0)
   {
      Print("[CONFIG ERROR] InpATRPeriod must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSLTPMode == SLTP_ATR && (InpATRMultiplierSL <= 0.0 || InpATRMultiplierTP <= 0.0))
   {
      Print("[CONFIG ERROR] ATR SL and TP multipliers must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSLTPMode == SLTP_FIXED_PIPS && (InpFixedSLPips <= 0.0 || InpFixedTPPips <= 0.0))
   {
      Print("[CONFIG ERROR] Fixed SL and TP pips must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpUseADXFilter && (InpADXPeriod <= 0 || InpMinADX < 0.0))
   {
      Print("[CONFIG ERROR] ADX period must be > 0 and InpMinADX >= 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLotMode == LOT_RISK_PERCENT && (InpRiskPercent <= 0.0 || InpRiskPercent > 10.0))
   {
      Print("[CONFIG ERROR] InpRiskPercent must be in (0, 10].");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLotMode == LOT_FIXED && InpFixedLots <= 0.0)
   {
      Print("[CONFIG ERROR] InpFixedLots must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxLotSize <= 0.0)
   {
      Print("[CONFIG ERROR] InpMaxLotSize must be > 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   // 3. Smart pip / handle unit size for FX, Gold & Indices
   g_pipSize = BotBridge_PipSize(_Symbol);

   // 4. Configure CTrade
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   // 5. Create indicator handles
   g_handleFast  = iMA(_Symbol, _Period, InpFastPeriod,  0, InpMAMethod, InpAppliedPrice);
   g_handleSlow  = iMA(_Symbol, _Period, InpSlowPeriod,  0, InpMAMethod, InpAppliedPrice);
   g_handleTrend = iMA(_Symbol, _Period, InpTrendPeriod, 0, InpMAMethod, InpAppliedPrice);
   g_handleATR   = iATR(_Symbol, _Period, InpATRPeriod);
   g_handleADX   = iADX(_Symbol, _Period, InpADXPeriod);

   if(g_handleFast == INVALID_HANDLE || g_handleSlow == INVALID_HANDLE ||
      g_handleTrend == INVALID_HANDLE || g_handleATR == INVALID_HANDLE ||
      g_handleADX == INVALID_HANDLE)
   {
      PrintFormat("[INIT ERROR] Failed to create indicator handles. LastError=%d", GetLastError());
      ReleaseIndicators();
      return(INIT_FAILED);
   }

   // Record current bar time so attaching mid-bar does not trigger on stale bar [1]
   g_lastBarTime = iTime(_Symbol, _Period, 0);

   // Strategy Tester 15m-bucket equity CSV export (disabled when empty or optimizing)
   g_eqCsvHandle = INVALID_HANDLE;
   g_lastEqBarTime = 0;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
      {
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
         datetime initT = TimeCurrent();
         if(initT > 0)
         {
            datetime initBucket = (initT / 900) * 900;
            if(initBucket > 0)
            {
               g_lastEqBarTime = initBucket;
               FileWrite(g_eqCsvHandle, TimeToString(initBucket, TIME_DATE | TIME_MINUTES),
                         DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
                         DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
            }
         }
         EventSetTimer(60);
      }
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, GetCurrentSpreadPips(), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                          StringFormat("%s | Mode=%s | ADX>=%.1f | Risk=%.2f%%",
                                       InpTradeComment, EnumToString(InpEntryMode), InpMinADX, InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"entry_mode\":\"%s\",\"fast\":%d,\"slow\":%d,\"trend\":%d,"
                                       "\"use_adx\":%s,\"min_adx\":%.1f,\"sltp_mode\":\"%s\",\"trail_mode\":\"%s\","
                                       "\"risk_pct\":%.2f,\"use_be\":%s,\"use_trail\":%s,\"max_spread\":%.2f,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpEntryMode),
                                       InpFastPeriod, InpSlowPeriod, InpTrendPeriod,
                                       BotBridge_JsonBool(InpUseADXFilter), InpMinADX,
                                       EnumToString(InpSLTPMode), EnumToString(InpTrailMode),
                                       InpRiskPercent, BotBridge_JsonBool(InpUseBreakEven),
                                       BotBridge_JsonBool(InpUseTrailingStop), InpMaxSpreadPips, InpMaxDailyLossPct));

   PrintFormat("[INIT OK] %s v1.10 on %s (%s) | Mode=%s | ADX=%s(>=%.1f) | SL/TP=%s | Trail=%s | PipSize=%.5f | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period),
               EnumToString(InpEntryMode), (InpUseADXFilter ? "ON" : "OFF"), InpMinADX,
               EnumToString(InpSLTPMode), EnumToString(InpTrailMode), g_pipSize, InpMagicNumber);

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_eqCsvHandle != INVALID_HANDLE)
   {
      EventKillTimer();
      datetime finalT = TimeCurrent();
      if(finalT > g_lastEqBarTime)
         FileWrite(g_eqCsvHandle, TimeToString(finalT, TIME_DATE | TIME_MINUTES),
                   DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
                   DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
      FileFlush(g_eqCsvHandle);
      FileClose(g_eqCsvHandle);
      g_eqCsvHandle = INVALID_HANDLE;
   }
   ReleaseIndicators();
   if(!MQLInfoInteger(MQL_OPTIMIZATION))
      Comment("");
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

//+------------------------------------------------------------------+
//| Record Strategy Tester 15m-bucket balance & equity CSV           |
//+------------------------------------------------------------------+
void RecordTesterEquity()
{
   if(g_eqCsvHandle == INVALID_HANDLE) return;
   datetime nowT = TimeCurrent();
   if(nowT <= 0) return;
   datetime bucket = (nowT / 900) * 900;
   if(bucket == 0 || bucket <= g_lastEqBarTime) return;
   g_lastEqBarTime = bucket;
   FileWrite(g_eqCsvHandle, TimeToString(bucket, TIME_DATE | TIME_MINUTES),
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
}

//+------------------------------------------------------------------+
//| Verify full trade mode and fresh symbol tick                     |
//+------------------------------------------------------------------+
bool IsQuoteFreshAndTradable(MqlTick &outTick)
{
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   if(!SymbolInfoTick(_Symbol, outTick))
      return(false);
   datetime nowT = TimeCurrent();
   if(outTick.time > 0 && (nowT - outTick.time) > 300)
      return(false);
   if(outTick.ask <= 0.0 || outTick.bid <= 0.0 || outTick.ask < outTick.bid)
      return(false);
   return(true);
}

//+------------------------------------------------------------------+
//| Release indicator handles safely                                 |
//+------------------------------------------------------------------+
void ReleaseIndicators()
{
   if(g_handleFast  != INVALID_HANDLE) { IndicatorRelease(g_handleFast);  g_handleFast  = INVALID_HANDLE; }
   if(g_handleSlow  != INVALID_HANDLE) { IndicatorRelease(g_handleSlow);  g_handleSlow  = INVALID_HANDLE; }
   if(g_handleTrend != INVALID_HANDLE) { IndicatorRelease(g_handleTrend); g_handleTrend = INVALID_HANDLE; }
   if(g_handleATR   != INVALID_HANDLE) { IndicatorRelease(g_handleATR);   g_handleATR   = INVALID_HANDLE; }
   if(g_handleADX   != INVALID_HANDLE) { IndicatorRelease(g_handleADX);   g_handleADX   = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   RecordTesterEquity();

   // Ensure enough historical bars are loaded
   if(Bars(_Symbol, _Period) < InpTrendPeriod + 5)
      return;

   // Manage Break-Even and Trailing Stop on open positions every tick
   ManageOpenPositions();

   // Check for newly closed bar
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
      OnNewBar();
      g_lastHudTime = 0; // Refresh HUD on new bar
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
      BotBridge_Heartbeat(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                          (g_dailyHalted ? "HALTED" : "ACTIVE"), InpTradeComment,
                          GetCurrentSpreadPips(), g_lastATR);
}

void OnTimer()
{
   RecordTesterEquity();
}

//+------------------------------------------------------------------+
//| Executed once per newly closed candle                            |
//+------------------------------------------------------------------+
void OnNewBar()
{
   double fast[], slow[], trend[], atr[], adx[], plusDI[], minusDI[];
   if(!ReadIndicatorBuffers(fast, slow, trend, atr, adx, plusDI, minusDI))
      return;

   g_lastATR = atr[1];

   if(BotBridge_IsPaused(InpMagicNumber))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   double open1  = iOpen(_Symbol, _Period, 1);
   double high1  = iHigh(_Symbol, _Period, 1);
   double low1   = iLow(_Symbol, _Period, 1);
   double close1 = iClose(_Symbol, _Period, 1);
   if(close1 <= 0.0 || open1 <= 0.0)
      return;

   bool crossUp   = (fast[2] <= slow[2]) && (fast[1] > slow[1]);
   bool crossDown = (fast[2] >= slow[2]) && (fast[1] < slow[1]);

   // 1. Optional exit on opposite 20/50 crossover
   if(InpCloseOnOppositeCross)
   {
      if(crossDown)
         CloseSymbolPositions(POSITION_TYPE_BUY, "Opposite 20/50 bearish crossover");
      if(crossUp)
         CloseSymbolPositions(POSITION_TYPE_SELL, "Opposite 20/50 bullish crossover");
   }

   // 2. Only hold one position per symbol & magic number
   if(CountOwnPositions() > 0)
      return;

   // 3. Evaluate entry signal on completed bars [1] and [2]
   int signal = EvaluateEntrySignal(fast, slow, trend, open1, high1, low1, close1, crossUp, crossDown);
   if(signal == 0)
      return;

   string sigDir = (signal > 0) ? "BUY" : "SELL";

   // 4. ADX trend-strength filter
   if(InpUseADXFilter)
   {
      if(adx[1] < InpMinADX)
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                     "ADX_TOO_LOW", StringFormat("%s ADX=%.1f < %.1f", sigDir, adx[1], InpMinADX),
                                     StringFormat("{\"signal\":\"%s\",\"adx\":%.2f,\"min_adx\":%.2f,\"plus_di\":%.2f,\"minus_di\":%.2f}",
                                                  sigDir, adx[1], InpMinADX, plusDI[1], minusDI[1]));
         return;
      }
      if(InpRequireDIDirection)
      {
         if((signal > 0 && plusDI[1] <= minusDI[1]) || (signal < 0 && minusDI[1] <= plusDI[1]))
         {
            BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                        "DI_DIRECTION_MISMATCH", StringFormat("%s +DI=%.1f -DI=%.1f", sigDir, plusDI[1], minusDI[1]),
                                        StringFormat("{\"signal\":\"%s\",\"adx\":%.2f,\"plus_di\":%.2f,\"minus_di\":%.2f}",
                                                     sigDir, adx[1], plusDI[1], minusDI[1]));
            return;
         }
      }
   }

   // 5. Verify terminal & account trading permissions
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      Print("[SKIP] Algo Trading is disabled in MT5 terminal or EA properties.");
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period, "ALGO_DISABLED", sigDir);
      return;
   }

   // 6. Daily loss circuit breaker
   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      PrintFormat("[CIRCUIT BREAKER] Daily P&L %.2f%% breached limit -%.2f%%. Blocking new entry.",
                  dailyPnLPct, InpMaxDailyLossPct);
      BotBridge_LogRiskGuard(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f,\"signal\":\"%s\"}",
                                          dailyPnLPct, InpMaxDailyLossPct, sigDir));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                  "DAILY_LOSS_CAP", StringFormat("%.2f%%", dailyPnLPct));
      return;
   }
   g_dailyHalted = false;

   // 7. Session & Friday cutoff filter
   if(!IsWithinTradingWindow())
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                  "OFF_SESSION_OR_FRIDAY", sigDir);
      return;
   }

   // 8. Spread filter
   double spreadPips = GetCurrentSpreadPips();
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      PrintFormat("[SKIP] Spread %.2f pips exceeds MaxSpreadPips %.2f.", spreadPips, InpMaxSpreadPips);
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                  "SPREAD_TOO_WIDE", StringFormat("%.2fp > %.2fp", spreadPips, InpMaxSpreadPips),
                                  StringFormat("{\"signal\":\"%s\",\"spread_pips\":%.2f,\"max_spread\":%.2f}",
                                               sigDir, spreadPips, InpMaxSpreadPips));
      return;
   }

   // 9. Compute SL/TP distances and lot size, then submit order
   double slDist = 0.0;
   double tpDist = 0.0;
   if(InpSLTPMode == SLTP_ATR)
   {
      if(atr[1] <= 0.0)
         return;
      slDist = atr[1] * InpATRMultiplierSL;
      tpDist = atr[1] * InpATRMultiplierTP;
   }
   else
   {
      slDist = InpFixedSLPips * g_pipSize;
      tpDist = InpFixedTPPips * g_pipSize;
   }

   double minStopDist = GetBrokerMinStopDistance();
   if(slDist < minStopDist) slDist = minStopDist;
   if(tpDist < minStopDist) tpDist = minStopDist;

   double lots = CalculateLotSize(slDist);
   if(lots <= 0.0)
   {
      Print("[SKIP] Calculated lot size is invalid or zero.");
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                  "LOT_SIZE_ZERO", sigDir);
      return;
   }

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string featJson = StringFormat(
      "{\"strategy_family\":\"MA_20_50_200\",\"entry_mode\":\"%s\",\"sltp_mode\":\"%s\","
      "\"fast_ma\":%.*f,\"slow_ma\":%.*f,\"trend_ma\":%.*f,\"adx\":%.2f,\"plus_di\":%.2f,\"minus_di\":%.2f,"
      "\"atr_pips\":%.2f,\"cross_up\":%s,\"cross_down\":%s}",
      EnumToString(InpEntryMode), EnumToString(InpSLTPMode),
      digits, fast[1], digits, slow[1], digits, trend[1],
      adx[1], plusDI[1], minusDI[1],
      (g_pipSize > 0.0 ? atr[1] / g_pipSize : 0.0),
      BotBridge_JsonBool(crossUp), BotBridge_JsonBool(crossDown));

   if(ExecuteEntry(signal, lots, slDist, tpDist, featJson))
      g_lastEntryBarTime = g_lastBarTime;
}

//+------------------------------------------------------------------+
//| Read indicator series buffers (index 1 = last closed bar)        |
//+------------------------------------------------------------------+
bool ReadIndicatorBuffers(double &fast[], double &slow[], double &trend[], double &atr[],
                          double &adx[], double &plusDI[], double &minusDI[])
{
   ArraySetAsSeries(fast,    true);
   ArraySetAsSeries(slow,    true);
   ArraySetAsSeries(trend,   true);
   ArraySetAsSeries(atr,     true);
   ArraySetAsSeries(adx,     true);
   ArraySetAsSeries(plusDI,  true);
   ArraySetAsSeries(minusDI, true);

   if(CopyBuffer(g_handleFast,  0, 0, 3, fast)    < 3 ||
      CopyBuffer(g_handleSlow,  0, 0, 3, slow)    < 3 ||
      CopyBuffer(g_handleTrend, 0, 0, 3, trend)   < 3 ||
      CopyBuffer(g_handleATR,   0, 0, 3, atr)     < 3 ||
      CopyBuffer(g_handleADX,   0, 0, 3, adx)     < 3 ||
      CopyBuffer(g_handleADX,   1, 0, 3, plusDI)  < 3 ||
      CopyBuffer(g_handleADX,   2, 0, 3, minusDI) < 3)
   {
      PrintFormat("[DATA WARN] Failed to copy indicator buffers. LastError=%d", GetLastError());
      return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| Evaluate 20/50/200 strategy signal: +1 Buy, -1 Sell, 0 None      |
//+------------------------------------------------------------------+
int EvaluateEntrySignal(const double &fast[], const double &slow[], const double &trend[],
                        const double open1, const double high1, const double low1, const double close1,
                        const bool crossUp, const bool crossDown)
{
   if(InpEntryMode == ENTRY_TREND_FILTERED)
   {
      bool bullTrend = (close1 > trend[1]) && (!InpRequireSlowVsTrend || slow[1] > trend[1]);
      bool bearTrend = (close1 < trend[1]) && (!InpRequireSlowVsTrend || slow[1] < trend[1]);

      if(crossUp && bullTrend)   return(1);
      if(crossDown && bearTrend) return(-1);
      return(0);
   }

   if(InpEntryMode == ENTRY_TRIPLE_ALIGNMENT)
   {
      bool bullNow  = (fast[1] > slow[1]) && (slow[1] > trend[1]);
      bool bullPrev = (fast[2] > slow[2]) && (slow[2] > trend[2]);
      if(bullNow && !bullPrev) return(1);

      bool bearNow  = (fast[1] < slow[1]) && (slow[1] < trend[1]);
      bool bearPrev = (fast[2] < slow[2]) && (slow[2] < trend[2]);
      if(bearNow && !bearPrev) return(-1);
      return(0);
   }

   // ENTRY_MA_PULLBACK: 20/50/200 trend stack + pullback into MA zone + directional rejection close
   if(InpPullbackCooldownBars > 0 && g_lastEntryBarTime > 0)
   {
      int barsSince = Bars(_Symbol, _Period, g_lastEntryBarTime, g_lastBarTime) - 1;
      if(barsSince < InpPullbackCooldownBars)
         return(0);
   }

   double pullbackLevel = InpPullbackUseSlowZone ? slow[1] : fast[1];

   // Bullish stack (20 > 50 > 200, fast MA rising), candle dips to MA zone above 200 MA, closes bullish above 20 MA
   bool bullStack = (fast[1] > slow[1]) && (slow[1] > trend[1]) && (fast[1] > fast[2]);
   if(bullStack && low1 <= pullbackLevel && low1 > trend[1] && close1 > fast[1] && close1 > open1)
      return(1);

   // Bearish stack (20 < 50 < 200, fast MA falling), candle rallies to MA zone below 200 MA, closes bearish below 20 MA
   bool bearStack = (fast[1] < slow[1]) && (slow[1] < trend[1]) && (fast[1] < fast[2]);
   if(bearStack && high1 >= pullbackLevel && high1 < trend[1] && close1 < fast[1] && close1 < open1)
      return(-1);

   return(0);
}

//+------------------------------------------------------------------+
//| Execute market Buy or Sell order with SL/TP and margin check     |
//+------------------------------------------------------------------+
bool ExecuteEntry(const int signal, const double lots, const double slDist, const double tpDist,
                  const string featuresJson = "{}")
{
   MqlTick tick;
   if(!IsQuoteFreshAndTradable(tick))
      return(false);

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask = tick.ask;
   double bid = tick.bid;

   ENUM_ORDER_TYPE orderType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entryPrice = (signal > 0) ? ask : bid;
   double slPrice    = (signal > 0) ? NormalizeDouble(entryPrice - slDist, digits)
                                    : NormalizeDouble(entryPrice + slDist, digits);
   double tpPrice    = (signal > 0) ? NormalizeDouble(entryPrice + tpDist, digits)
                                    : NormalizeDouble(entryPrice - tpDist, digits);

   // Margin check
   double marginRequired = 0.0;
   if(!OrderCalcMargin(orderType, _Symbol, lots, entryPrice, marginRequired))
   {
      PrintFormat("[SKIP] OrderCalcMargin failed. LastError=%d", GetLastError());
      return(false);
   }
   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(marginRequired > freeMargin * 0.90)
   {
      PrintFormat("[SKIP] Insufficient free margin (need=%.2f, free=%.2f).", marginRequired, freeMargin);
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                  "MARGIN_INSUFFICIENT", StringFormat("need=%.2f free=%.2f", marginRequired, freeMargin));
      return(false);
   }

   g_trade.SetTypeFillingBySymbol(_Symbol);
   bool ok = false;
   if(signal > 0)
      ok = g_trade.Buy(lots, _Symbol, ask, slPrice, tpPrice, InpTradeComment);
   else
      ok = g_trade.Sell(lots, _Symbol, bid, slPrice, tpPrice, InpTradeComment);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      PrintFormat("[ORDER OK] %s %.2f %s @ %.*f | SL=%.*f | TP=%.*f | Retcode=%u (%s)",
                  (signal > 0 ? "BUY" : "SELL"), lots, _Symbol, digits, fillP, digits, slPrice, digits, tpPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      BotBridge_LogTradeOpen(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period, tk,
                             (signal > 0 ? "BUY" : "SELL"), lots, entryPrice, fillP, slPrice, tpPrice,
                             GetCurrentSpreadPips(), g_lastATR, InpTradeComment, featuresJson, g_pipSize);
      return(true);
   }

   uint rc = g_trade.ResultRetcode();
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
   {
      datetime nowT = TimeCurrent();
      if((nowT - g_lastOrderFailLog) >= 3600)
      {
         g_lastOrderFailLog = nowT;
         PrintFormat("[ORDER SKIP] %s %.2f %s | Retcode=%u (%s)",
                     (signal > 0 ? "BUY" : "SELL"), lots, _Symbol, rc, g_trade.ResultRetcodeDescription());
      }
      return(false);
   }

   PrintFormat("[ORDER FAILED] %s %.2f %s | Retcode=%u (%s) | LastError=%d",
               (signal > 0 ? "BUY" : "SELL"), lots, _Symbol,
               rc, g_trade.ResultRetcodeDescription(), GetLastError());
   BotBridge_LogOrderError(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                           (signal > 0 ? "BUY" : "SELL"),
                           rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                           entryPrice, lots, slPrice, tpPrice, InpTradeComment);
   return(false);
}

//+------------------------------------------------------------------+
//| Position sizing (dynamic % equity risk or fixed lots)            |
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
      if(slDistPrice <= 0.0)
         return(0.0);

      double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);

      if(tickSize <= 0.0 || tickValue <= 0.0)
      {
         Print("[LOT WARN] Invalid symbol tick size/value.");
         return(0.0);
      }

      double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney   = equity * (InpRiskPercent / 100.0);
      double moneyPerLot = (slDistPrice / tickSize) * tickValue;

      if(moneyPerLot <= 0.0)
         return(0.0);

      rawLots = riskMoney / moneyPerLot;
   }

   double cappedMax = MathMin(volMax, InpMaxLotSize);
   double stepped   = MathFloor(rawLots / volStep) * volStep;

   if(stepped < volMin)
   {
      if(InpLotMode == LOT_FIXED)
         stepped = volMin;
      else
         return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep) * volStep;

   int volDigits = GetVolumeDigits(volStep);
   return(NormalizeDouble(stepped, volDigits));
}

//+------------------------------------------------------------------+
//| Determine decimal precision of volume step                       |
//+------------------------------------------------------------------+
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
//| Break-Even & Trailing Stop management (ATR-scaled or Fixed Pips) |
//+------------------------------------------------------------------+
void ManageOpenPositions()
{
   if(!InpUseBreakEven && !InpUseTrailingStop)
      return;

   int total = PositionsTotal();
   if(total == 0)
      return;

   datetime m15Bar = iTime(_Symbol, PERIOD_M15, 0);
   if(g_lastClosedBarM15 != 0 && m15Bar == g_lastClosedBarM15)
      return;

   MqlTick tick;
   if(!IsQuoteFreshAndTradable(tick))
      return;

   // Ensure we have current closed-bar ATR when using ATR-scaled management
   double atrDist = g_lastATR;
   if(InpTrailMode == TRAIL_ATR && atrDist <= 0.0)
   {
      double atrBuf[];
      ArraySetAsSeries(atrBuf, true);
      if(CopyBuffer(g_handleATR, 0, 0, 2, atrBuf) >= 2)
      {
         atrDist = atrBuf[1];
         g_lastATR = atrDist;
      }
   }
   if(InpTrailMode == TRAIL_ATR && atrDist <= 0.0)
      return;

   double beTriggerDist  = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpBreakEvenTriggerATR) : (InpBreakEvenTriggerPips * g_pipSize);
   double beLockDist     = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpBreakEvenLockATR)    : (InpBreakEvenLockPips * g_pipSize);
   double trailStartDist = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpTrailStartATR)       : (InpTrailingStopPips * g_pipSize);
   double trailDist      = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpTrailDistATR)        : (InpTrailingStopPips * g_pipSize);
   double trailStepDist  = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpTrailStepATR)        : (InpTrailingStepPips * g_pipSize);

   int digits     = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = tick.ask;
   double bid     = tick.bid;
   double minStop = GetBrokerMinStopDistance();
   double freeze  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);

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
      double newSL     = currentSL;

      if(posType == POSITION_TYPE_BUY)
      {
         double profitDist = bid - openPrice;
         bool isBEMove = false, isTrailMove = false;

         if(InpUseBreakEven && profitDist >= beTriggerDist)
         {
            double beSL = NormalizeDouble(openPrice + beLockDist, digits);
            if(beSL > newSL && (bid - beSL) >= minStop) { newSL = beSL; isBEMove = true; }
         }

         if(InpUseTrailingStop && profitDist >= trailStartDist)
         {
            double trailSL = NormalizeDouble(bid - trailDist, digits);
            if(trailSL > openPrice && (trailSL - newSL) >= trailStepDist && (bid - trailSL) >= minStop)
            {
               newSL = trailSL;
               isTrailMove = true;
            }
         }

         if(newSL > currentSL + _Point && (currentSL == 0.0 || MathAbs(bid - currentSL) > freeze))
         {
            if(g_trade.PositionModify(ticket, newSL, currentTP))
            {
               PrintFormat("[MODIFY OK] Ticket=%I64u BUY SL moved %.*f -> %.*f", ticket, digits, currentSL, digits, newSL);
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED"),
                                        InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period, ticket, "BUY",
                                        StringFormat("SL %.*f -> %.*f", digits, currentSL, digits, newSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"atr\":%.*f}",
                                                     ticket, digits, currentSL, digits, newSL, digits, atrDist));
            }
            else
            {
               uint rc = g_trade.ResultRetcode();
               if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF)
               {
                  g_lastClosedBarM15 = m15Bar;
                  datetime nowT = TimeCurrent();
                  if((nowT - g_lastModifyFailLog) >= 3600)
                  {
                     g_lastModifyFailLog = nowT;
                     PrintFormat("[MODIFY SKIP] Ticket=%I64u BUY rc=%u (%s)", ticket, rc, g_trade.ResultRetcodeDescription());
                  }
                  break;
               }
               else if(rc != TRADE_RETCODE_NO_CHANGES)
               {
                  datetime nowT = TimeCurrent();
                  if((nowT - g_lastModifyFailLog) >= 3600)
                  {
                     g_lastModifyFailLog = nowT;
                     PrintFormat("[MODIFY WARN] Ticket=%I64u BUY rc=%u (%s)", ticket, rc, g_trade.ResultRetcodeDescription());
                  }
               }
            }
         }
      }
      else if(posType == POSITION_TYPE_SELL)
      {
         double profitDist = openPrice - ask;
         bool isBEMove = false, isTrailMove = false;

         if(InpUseBreakEven && profitDist >= beTriggerDist)
         {
            double beSL = NormalizeDouble(openPrice - beLockDist, digits);
            if((newSL == 0.0 || beSL < newSL) && (beSL - ask) >= minStop) { newSL = beSL; isBEMove = true; }
         }

         if(InpUseTrailingStop && profitDist >= trailStartDist)
         {
            double trailSL = NormalizeDouble(ask + trailDist, digits);
            if(trailSL < openPrice && (newSL == 0.0 || (newSL - trailSL) >= trailStepDist) && (trailSL - ask) >= minStop)
            {
               newSL = trailSL;
               isTrailMove = true;
            }
         }

         if(newSL > 0.0 && (currentSL == 0.0 || newSL < currentSL - _Point) &&
            (currentSL == 0.0 || MathAbs(currentSL - ask) > freeze))
         {
            if(g_trade.PositionModify(ticket, newSL, currentTP))
            {
               PrintFormat("[MODIFY OK] Ticket=%I64u SELL SL moved %.*f -> %.*f", ticket, digits, currentSL, digits, newSL);
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED"),
                                        InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period, ticket, "SELL",
                                        StringFormat("SL %.*f -> %.*f", digits, currentSL, digits, newSL),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"atr\":%.*f}",
                                                     ticket, digits, currentSL, digits, newSL, digits, atrDist));
            }
            else
            {
               uint rc = g_trade.ResultRetcode();
               if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF)
               {
                  g_lastClosedBarM15 = m15Bar;
                  datetime nowT = TimeCurrent();
                  if((nowT - g_lastModifyFailLog) >= 3600)
                  {
                     g_lastModifyFailLog = nowT;
                     PrintFormat("[MODIFY SKIP] Ticket=%I64u SELL rc=%u (%s)", ticket, rc, g_trade.ResultRetcodeDescription());
                  }
                  break;
               }
               else if(rc != TRADE_RETCODE_NO_CHANGES)
               {
                  datetime nowT = TimeCurrent();
                  if((nowT - g_lastModifyFailLog) >= 3600)
                  {
                     g_lastModifyFailLog = nowT;
                     PrintFormat("[MODIFY WARN] Ticket=%I64u SELL rc=%u (%s)", ticket, rc, g_trade.ResultRetcodeDescription());
                  }
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Close open positions of given direction for this symbol & magic  |
//+------------------------------------------------------------------+
void CloseSymbolPositions(const ENUM_POSITION_TYPE targetType, const string reason)
{
   datetime m15Bar = iTime(_Symbol, PERIOD_M15, 0);
   if(g_lastClosedBarM15 != 0 && m15Bar == g_lastClosedBarM15)
      return;

   MqlTick tick;
   if(!IsQuoteFreshAndTradable(tick))
      return;

   g_trade.SetTypeFillingBySymbol(_Symbol);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != targetType) continue;

      double vol = PositionGetDouble(POSITION_VOLUME);
      double prof = PositionGetDouble(POSITION_PROFIT);
      string dirStr = (targetType == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      if(g_trade.PositionClose(ticket))
      {
         PrintFormat("[CLOSE OK] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period,
                                  ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f,\"reason\":\"%s\"}",
                                               ticket, vol, prof, BotBridge_JsonEscape(reason)));
      }
      else
      {
         uint rc = g_trade.ResultRetcode();
         if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF)
         {
            g_lastClosedBarM15 = m15Bar;
            datetime nowT = TimeCurrent();
            if((nowT - g_lastCloseFailLog) >= 3600)
            {
               g_lastCloseFailLog = nowT;
               PrintFormat("[CLOSE SKIP] Ticket=%I64u | Retcode=%u (%s)",
                           ticket, rc, g_trade.ResultRetcodeDescription());
            }
            break;
         }
         PrintFormat("[CLOSE FAILED] Ticket=%I64u | Retcode=%u (%s)",
                     ticket, rc, g_trade.ResultRetcodeDescription());
         BotBridge_LogOrderError(InpMagicNumber, "MA_20_50_200_EA", _Symbol, _Period, dirStr,
                                 rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, vol, 0.0, 0.0, "SIGNAL_EXIT: " + reason);
      }
   }
}

//+------------------------------------------------------------------+
//| Count open positions belonging to this EA on current symbol      |
//+------------------------------------------------------------------+
int CountOwnPositions()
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

//+------------------------------------------------------------------+
//| Daily Loss Circuit Breaker (restart-safe via deal history)       |
//+------------------------------------------------------------------+
bool IsDailyLossLimitHit(double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(InpMaxDailyLossPct <= 0.0)
      return(false);

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime dayStart = StructToTime(dt);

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

   double balance       = AccountInfoDouble(ACCOUNT_BALANCE);
   double floatingPnL   = AccountInfoDouble(ACCOUNT_PROFIT);
   double dayStartBal   = balance - realizedToday;
   if(dayStartBal <= 0.0)
      return(false);

   double totalDailyPnL = realizedToday + floatingPnL;
   outDailyPnLPct       = (totalDailyPnL / dayStartBal) * 100.0;

   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

//+------------------------------------------------------------------+
//| Check trading hours & Friday late-entry cutoff                   |
//+------------------------------------------------------------------+
bool IsWithinTradingWindow()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return(false);

   if(!InpUseSessionFilter)
      return(true);

   if(InpSessionStartHour <= InpSessionEndHour)
      return(dt.hour >= InpSessionStartHour && dt.hour < InpSessionEndHour);

   return(dt.hour >= InpSessionStartHour || dt.hour < InpSessionEndHour);
}

//+------------------------------------------------------------------+
//| Helper: Current spread in pips                                   |
//+------------------------------------------------------------------+
double GetCurrentSpreadPips()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(g_pipSize <= 0.0) return(0.0);
   return((ask - bid) / g_pipSize);
}

//+------------------------------------------------------------------+
//| Helper: Minimum broker stop distance + safety buffer             |
//+------------------------------------------------------------------+
double GetBrokerMinStopDistance()
{
   double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long   stopLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return((stopLevel + 2) * point);
}

//+------------------------------------------------------------------+
//| Compact on-chart status display                                  |
//+------------------------------------------------------------------+
void UpdateChartHUD()
{
   double fast[], slow[], trend[], atr[], adx[], plusDI[], minusDI[];
   if(!ReadIndicatorBuffers(fast, slow, trend, atr, adx, plusDI, minusDI))
      return;

   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.10 [%s] | %s %s (%s)\n"
      "MA(%d/%d/%d): %.*f / %.*f / %.*f\n"
      "ATR(%d): %.1f pips | ADX(%d): %.1f (min %.1f) | Spread: %.1f pips\n"
      "Open Positions: %d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period), EnumToString(InpEntryMode),
      InpFastPeriod, InpSlowPeriod, InpTrendPeriod,
      digits, fast[1], digits, slow[1], digits, trend[1],
      InpATRPeriod, (g_pipSize > 0.0 ? atr[1] / g_pipSize : 0.0),
      InpADXPeriod, adx[1], InpMinADX, GetCurrentSpreadPips(),
      CountOwnPositions(), dailyPnLPct, (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[HALTED]" : "[ACTIVE]"))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
