//+------------------------------------------------------------------+
//|                                         MTF_TrendPullback_EA.mq5 |
//|           Multi-Timeframe (H1 20/50/200 Trend + M5/M15 Execution)|
//|                                    Designed for MT5 (Wine / VPS) |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.00"
#property description "Multi-timeframe intraday EA targeting 2-3 high-quality trades/day: uses Higher-Timeframe"
#property description "(H1/H4) 20/50/200 EMA + ADX trend bias with closed-bar M5/M15 pullback or crossover entries,"
#property description "spread-to-SL guard, volatility filter, daily trade/loss caps, and demo-first safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_MTF_TRIGGER
{
   TRIGGER_PULLBACK_RSI    = 0, // LTF Pullback to Fast EMA + RSI Dip + Rejection Close
   TRIGGER_LTF_EMA_CROSS   = 1, // LTF Fast/Slow EMA Crossover in HTF Trend Direction
   TRIGGER_PULLBACK_OR_X   = 2  // Either Pullback-RSI or LTF EMA Crossover
};

enum ENUM_SLTP_MODE
{
   SLTP_ATR        = 0, // ATR Multiple (Execution Timeframe)
   SLTP_FIXED_PIPS = 1  // Fixed Pips
};

enum ENUM_TRAIL_MODE
{
   TRAIL_ATR        = 0, // ATR-Scaled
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
input group "=== Higher Timeframe (HTF) Trend Filter ==="
input ENUM_TIMEFRAMES    InpTrendTF               = PERIOD_H1;             // HTF Trend Timeframe (H1 recommended for M5/M15)
input int                InpHTFFastPeriod         = 20;                    // HTF Fast EMA Period
input int                InpHTFSlowPeriod         = 50;                    // HTF Slow EMA Period
input int                InpHTFTrendPeriod        = 200;                   // HTF Macro Trend EMA Period
input ENUM_MA_METHOD     InpHTFMAMethod           = MODE_EMA;              // HTF MA Method
input bool               InpHTFRequireCloseVsSlow = true;                  // HTF: Require Close > Slow MA (Buy) / < Slow MA (Sell)
input bool               InpHTFRequireFastSlope   = true;                  // HTF: Require Fast MA Sloping in Trend Direction
input bool               InpHTFUseADX             = true;                  // HTF: Enable ADX Trend-Strength Filter
input int                InpHTFADXPeriod          = 14;                    // HTF ADX Period
input double             InpHTFMinADX             = 20.0;                  // HTF Minimum ADX
input bool               InpHTFRequireDI          = false;                 // HTF: Require +DI > -DI (Buy) / -DI > +DI (Sell)

input group "=== Execution Timeframe (M5 / M15) Entry Logic ==="
input ENUM_MTF_TRIGGER   InpTriggerMode           = TRIGGER_PULLBACK_RSI;  // LTF Entry Trigger Mode
input int                InpLTFFastPeriod         = 20;                    // LTF Fast EMA Period (Pullback / Fast Cross)
input int                InpLTFSlowPeriod         = 50;                    // LTF Slow EMA Period (Structure / Slow Cross)
input ENUM_MA_METHOD     InpLTFMAMethod           = MODE_EMA;              // LTF MA Method
input bool               InpRespectLTFSlowMA      = true;                  // Pullback Mode: Require Close Above/Below LTF Slow MA
input bool               InpUseRSIPullback        = true;                  // Pullback Mode: Require LTF RSI Dip/Bounce
input int                InpLTFRSIPeriod          = 14;                    // LTF RSI Period
input double             InpRSIBuyMax             = 48.0;                  // Pullback Buy: RSI <= This on Bar [1] or [2]
input double             InpRSISellMin            = 52.0;                  // Pullback Sell: RSI >= This on Bar [1] or [2]
input double             InpMinCandleBodyATR      = 0.20;                  // Pullback Mode: Min Rejection Body (x ATR, 0 = Off)
input int                InpCooldownBars          = 6;                     // Min LTF Bars Between Entries on Same Symbol

input group "=== Stop Loss, Take Profit & Trailing ==="
input ENUM_SLTP_MODE     InpSLTPMode              = SLTP_ATR;              // SL / TP Calculation Mode
input int                InpLTFATRPeriod          = 14;                    // LTF ATR Period
input double             InpATRMultiplierSL       = 2.0;                   // Stop Loss ATR Multiplier
input double             InpATRMultiplierTP       = 3.5;                   // Take Profit ATR Multiplier
input double             InpFixedSLPips           = 15.0;                  // Fixed Stop Loss (Pips)
input double             InpFixedTPPips           = 30.0;                  // Fixed Take Profit (Pips)
input ENUM_TRAIL_MODE    InpTrailMode             = TRAIL_ATR;             // Break-Even & Trailing Unit Mode
input bool               InpUseBreakEven          = false;                 // Enable Break-Even Stop
input double             InpBETriggerATR          = 2.5;                   // Break-Even Trigger (ATR multiple)
input double             InpBELockATR             = 0.15;                  // Break-Even Locked Profit (ATR multiple)
input double             InpBETriggerPips         = 12.0;                  // Break-Even Trigger (Fixed Pips)
input double             InpBELockPips            = 1.5;                   // Break-Even Locked Profit (Fixed Pips)
input bool               InpUseTrailingStop       = false;                 // Enable Trailing Stop
input double             InpTrailStartATR         = 4.0;                   // Trailing Activation Profit (ATR multiple)
input double             InpTrailDistATR          = 1.5;                   // Trailing Stop Distance (ATR multiple)
input double             InpTrailStepATR          = 0.25;                  // Minimum Trail Step (ATR multiple)
input double             InpTrailStopPips         = 15.0;                  // Trailing Stop Distance (Fixed Pips)
input double             InpTrailStepPips         = 3.0;                   // Minimum Trail Step (Fixed Pips)

input group "=== Intraday Volatility, Spread & Risk Controls ==="
input ENUM_LOT_MODE      InpLotMode               = LOT_RISK_PERCENT;      // Position Sizing Mode
input double             InpRiskPercent           = 0.75;                  // Risk Per Trade (% Equity)
input double             InpFixedLots             = 0.01;                  // Fixed Lot Size
input double             InpMaxLotSize            = 2.0;                   // Maximum Allowed Lot Size
input double             InpMinATRPips            = 3.0;                   // Skip Dead Markets if LTF ATR < Pips (0 = Off)
input double             InpMaxATRPips            = 40.0;                  // Skip News Spikes if LTF ATR > Pips (0 = Off)
input double             InpMaxSpreadPips         = 2.0;                   // Max Absolute Spread (Pips, 0 = Off)
input double             InpMaxSpreadToSLPct      = 15.0;                  // Max Spread as % of SL Distance (0 = Off)
input int                InpMaxTradesPerDay       = 3;                     // Max Entries Per Day on This Symbol (0 = Unlimited)
input int                InpMaxConsecLossesDay    = 2;                     // Stop Symbol for Day After N Consecutive Losses (0 = Off)
input int                InpMaxPortfolioPositions = 3;                     // Max Simultaneous Open Positions Across All Pairs (This Magic)
input double             InpMaxDailyLossPct       = 2.5;                   // Daily Account Loss Circuit Breaker (%, 0 = Off)
input ulong              InpMaxSlippagePoints     = 15;                    // Max Deviation / Slippage (Points)

input group "=== Session & Safety Guards ==="
input bool               InpUseSessionFilter      = true;                  // Enable London/NY Session Filter (Server Time)
input int                InpSessionStartHour      = 7;                     // Session Start Hour (0-23, Server Time)
input int                InpSessionEndHour        = 19;                    // Session End Hour (0-23, Server Time)
input bool               InpCloseAtSessionEnd     = false;                 // Force-Close Open Trade Outside Session
input bool               InpAvoidFridayLateEntry  = true;                  // Block New Entries Late Friday
input int                InpFridayCutoffHour      = 17;                    // Friday Cutoff Hour (Server Time)
input bool               InpAllowLiveTrading      = false;                 // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber           = 515200;                // EA Magic Number (Distinct from MA_20_50_200_EA)
input string             InpTradeComment          = "MTF_M5_M15";          // Order Comment
input bool               InpShowChartHUD          = true;                  // Display Status HUD on Chart
input string             InpTesterEquityFile      = "";                    // Strategy Tester Equity CSV (Empty = Off)

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade   g_trade;

// HTF Indicator Handles
int      g_hHTFFast  = INVALID_HANDLE;
int      g_hHTFSlow  = INVALID_HANDLE;
int      g_hHTFTrend = INVALID_HANDLE;
int      g_hHTFADX   = INVALID_HANDLE;

// LTF Indicator Handles
int      g_hLTFFast  = INVALID_HANDLE;
int      g_hLTFSlow  = INVALID_HANDLE;
int      g_hLTFRSI   = INVALID_HANDLE;
int      g_hLTFATR   = INVALID_HANDLE;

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
   // 1. Demo-first safety lock
   long tradeMode = AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(tradeMode == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveTrading)
   {
      Print("[SAFETY BLOCK] Real/Live account detected while InpAllowLiveTrading=false. ",
            "Validate on Demo first or explicitly enable InpAllowLiveTrading=true.");
      return(INIT_FAILED);
   }

   // 2. Validate timeframe hierarchy (HTF must be strictly higher than chart timeframe)
   if(PeriodSeconds(InpTrendTF) <= PeriodSeconds(_Period))
   {
      PrintFormat("[CONFIG ERROR] InpTrendTF (%s) must be higher than chart timeframe (%s).",
                  EnumToString(InpTrendTF), EnumToString(_Period));
      return(INIT_PARAMETERS_INCORRECT);
   }

   // 3. Validate periods & risk parameters
   if(InpHTFFastPeriod <= 0 || InpHTFSlowPeriod <= InpHTFFastPeriod || InpHTFTrendPeriod <= InpHTFSlowPeriod)
   {
      Print("[CONFIG ERROR] Require 0 < HTFFast < HTFSlow < HTFTrend.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLTFFastPeriod <= 0 || InpLTFSlowPeriod <= InpLTFFastPeriod)
   {
      Print("[CONFIG ERROR] Require 0 < LTFFast < LTFSlow.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpLTFATRPeriod <= 0 || InpLTFRSIPeriod <= 0 || InpHTFADXPeriod <= 0)
   {
      Print("[CONFIG ERROR] ATR, RSI, and ADX periods must be > 0.");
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
   if(InpLotMode == LOT_RISK_PERCENT && (InpRiskPercent <= 0.0 || InpRiskPercent > 5.0))
   {
      Print("[CONFIG ERROR] InpRiskPercent must be in (0, 5.0] for intraday safety.");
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

   // 4. Smart pip / handle unit size for FX, Gold & Indices
   g_pipSize = BotBridge_PipSize(_Symbol);

   // 5. Configure CTrade
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   // 6. Create HTF & LTF indicator handles
   g_hHTFFast  = iMA(_Symbol, InpTrendTF, InpHTFFastPeriod,  0, InpHTFMAMethod, PRICE_CLOSE);
   g_hHTFSlow  = iMA(_Symbol, InpTrendTF, InpHTFSlowPeriod,  0, InpHTFMAMethod, PRICE_CLOSE);
   g_hHTFTrend = iMA(_Symbol, InpTrendTF, InpHTFTrendPeriod, 0, InpHTFMAMethod, PRICE_CLOSE);
   g_hHTFADX   = iADX(_Symbol, InpTrendTF, InpHTFADXPeriod);

   g_hLTFFast  = iMA(_Symbol, _Period, InpLTFFastPeriod, 0, InpLTFMAMethod, PRICE_CLOSE);
   g_hLTFSlow  = iMA(_Symbol, _Period, InpLTFSlowPeriod, 0, InpLTFMAMethod, PRICE_CLOSE);
   g_hLTFRSI   = iRSI(_Symbol, _Period, InpLTFRSIPeriod, PRICE_CLOSE);
   g_hLTFATR   = iATR(_Symbol, _Period, InpLTFATRPeriod);

   if(g_hHTFFast == INVALID_HANDLE || g_hHTFSlow == INVALID_HANDLE ||
      g_hHTFTrend == INVALID_HANDLE || g_hHTFADX == INVALID_HANDLE ||
      g_hLTFFast == INVALID_HANDLE || g_hLTFSlow == INVALID_HANDLE ||
      g_hLTFRSI == INVALID_HANDLE || g_hLTFATR == INVALID_HANDLE)
   {
      PrintFormat("[INIT ERROR] Failed to create one or more indicator handles. LastError=%d", GetLastError());
      ReleaseIndicators();
      return(INIT_FAILED);
   }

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
   BotBridge_Heartbeat(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, GetCurrentSpreadPips(), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                          StringFormat("%s | HTF=%s -> LTF=%s | Trigger=%s | Risk=%.2f%%",
                                       InpTradeComment, EnumToString(InpTrendTF), EnumToString(_Period),
                                       EnumToString(InpTriggerMode), InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"trend_tf\":\"%s\",\"trigger_mode\":\"%s\","
                                       "\"htf_min_adx\":%.1f,\"risk_pct\":%.2f,\"sltp_mode\":\"%s\",\"trail_mode\":\"%s\","
                                       "\"max_trades_day\":%d,\"max_consec_losses\":%d,\"max_daily_loss_pct\":%.2f,"
                                       "\"max_spread\":%.2f,\"max_spread_sl_pct\":%.1f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpTrendTF),
                                       EnumToString(InpTriggerMode), InpHTFMinADX, InpRiskPercent,
                                       EnumToString(InpSLTPMode), EnumToString(InpTrailMode),
                                       InpMaxTradesPerDay, InpMaxConsecLossesDay, InpMaxDailyLossPct,
                                       InpMaxSpreadPips, InpMaxSpreadToSLPct));

   PrintFormat("[INIT OK] %s v1.00 | %s | HTF=%s(%d/%d/%d ADX>=%.0f) -> LTF=%s(%s) | MaxTrades/Day=%d | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(InpTrendTF),
               InpHTFFastPeriod, InpHTFSlowPeriod, InpHTFTrendPeriod, InpHTFMinADX,
               EnumToString(_Period), EnumToString(InpTriggerMode), InpMaxTradesPerDay, InpMagicNumber);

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
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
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
//| Release all indicator handles safely                             |
//+------------------------------------------------------------------+
void ReleaseIndicators()
{
   if(g_hHTFFast  != INVALID_HANDLE) { IndicatorRelease(g_hHTFFast);  g_hHTFFast  = INVALID_HANDLE; }
   if(g_hHTFSlow  != INVALID_HANDLE) { IndicatorRelease(g_hHTFSlow);  g_hHTFSlow  = INVALID_HANDLE; }
   if(g_hHTFTrend != INVALID_HANDLE) { IndicatorRelease(g_hHTFTrend); g_hHTFTrend = INVALID_HANDLE; }
   if(g_hHTFADX   != INVALID_HANDLE) { IndicatorRelease(g_hHTFADX);   g_hHTFADX   = INVALID_HANDLE; }
   if(g_hLTFFast  != INVALID_HANDLE) { IndicatorRelease(g_hLTFFast);  g_hLTFFast  = INVALID_HANDLE; }
   if(g_hLTFSlow  != INVALID_HANDLE) { IndicatorRelease(g_hLTFSlow);  g_hLTFSlow  = INVALID_HANDLE; }
   if(g_hLTFRSI   != INVALID_HANDLE) { IndicatorRelease(g_hLTFRSI);   g_hLTFRSI   = INVALID_HANDLE; }
   if(g_hLTFATR   != INVALID_HANDLE) { IndicatorRelease(g_hLTFATR);   g_hLTFATR   = INVALID_HANDLE; }
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   RecordTesterEquity();

   // Ensure sufficient bars exist on BOTH LTF and HTF
   if(Bars(_Symbol, _Period) < InpLTFSlowPeriod + 10)
      return;
   if(Bars(_Symbol, InpTrendTF) < InpHTFTrendPeriod + 5)
      return;

   // Optional end-of-session flat protection
   if(InpCloseAtSessionEnd && InpUseSessionFilter && !IsWithinTradingWindow())
      CloseAllOwnSymbolPositions("End of trading session");

   // Manage Break-Even and Trailing Stop on open positions
   ManageOpenPositions();

   // Strictly evaluate entry signals once per newly closed LTF candle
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
      OnNewLTFBar();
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
      BotBridge_Heartbeat(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                          (g_dailyHalted ? "HALTED" : (IsWithinTradingWindow() ? "ACTIVE" : "OFF_SESSION")),
                          InpTradeComment, GetCurrentSpreadPips(), g_lastATR);
}

void OnTimer()
{
   RecordTesterEquity();
}

//+------------------------------------------------------------------+
//| Signal pipeline executed once per closed LTF candle              |
//+------------------------------------------------------------------+
void OnNewLTFBar()
{
   if(BotBridge_IsPaused(InpMagicNumber))
   {
      if(IsWithinTradingWindow())
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }

   // 1. Position limits: 1 per symbol + optional portfolio cap across all symbols
   if(CountSymbolPositions() > 0)
      return;
   if(InpMaxPortfolioPositions > 0 && CountPortfolioPositions() >= InpMaxPortfolioPositions)
      return;

   // 2. Session & Friday cutoff check
   if(!IsWithinTradingWindow())
      return;

   // 3. Cooldown between entries on this symbol
   if(InpCooldownBars > 0 && g_lastEntryBarTime > 0)
   {
      int barsSince = Bars(_Symbol, _Period, g_lastEntryBarTime, g_lastBarTime) - 1;
      if(barsSince < InpCooldownBars)
         return;
   }

   // 4. Restart-safe daily trade count & consecutive-loss circuit breaker
   int tradesToday = 0;
   int consecLosses = 0;
   GetDailySymbolStats(tradesToday, consecLosses);

   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay)
      return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay)
   {
      BotBridge_LogRiskGuard(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                             "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay),
                             StringFormat("{\"consec_losses\":%d,\"limit\":%d}", consecLosses, InpMaxConsecLossesDay));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                  "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay));
      return;
   }

   // 5. Account-wide daily loss circuit breaker
   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      PrintFormat("[CIRCUIT BREAKER] Daily P&L %.2f%% breached limit -%.2f%%. Blocking entry.",
                  dailyPnLPct, InpMaxDailyLossPct);
      BotBridge_LogRiskGuard(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f}", dailyPnLPct, InpMaxDailyLossPct));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                  "DAILY_LOSS_CAP", StringFormat("%.2f%%", dailyPnLPct));
      return;
   }
   g_dailyHalted = false;

   // 6. Read HTF trend bias strictly from closed HTF bars [1] and [2]
   double htfADXVal = 0.0;
   int htfBias = EvaluateHTFBias(htfADXVal);
   if(htfBias == 0)
      return;

   // 7. Read LTF indicators strictly from closed LTF bars [1] and [2]
   double ltfFast[], ltfSlow[], ltfRSI[], ltfATR[];
   if(!ReadLTFBuffers(ltfFast, ltfSlow, ltfRSI, ltfATR))
      return;

   g_lastATR = ltfATR[1];
   double atrPips = (g_pipSize > 0.0) ? (ltfATR[1] / g_pipSize) : 0.0;

   // 8. Volatility bounds filter (skip dead chop and extreme news spikes)
   if(InpMinATRPips > 0.0 && atrPips < InpMinATRPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                  "ATR_TOO_LOW", StringFormat("%.1fp < %.1fp", atrPips, InpMinATRPips),
                                  StringFormat("{\"atr_pips\":%.2f,\"min_atr\":%.2f,\"htf_bias\":%d}", atrPips, InpMinATRPips, htfBias));
      return;
   }
   if(InpMaxATRPips > 0.0 && atrPips > InpMaxATRPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                  "ATR_TOO_HIGH", StringFormat("%.1fp > %.1fp", atrPips, InpMaxATRPips),
                                  StringFormat("{\"atr_pips\":%.2f,\"max_atr\":%.2f,\"htf_bias\":%d}", atrPips, InpMaxATRPips, htfBias));
      return;
   }

   // 9. Evaluate LTF entry trigger aligned with HTF bias
   int signal = EvaluateLTFTrigger(htfBias, ltfFast, ltfSlow, ltfRSI, ltfATR[1]);
   if(signal == 0)
      return;

   string sigDir = (signal > 0) ? "BUY" : "SELL";

   // 10. Verify trading permissions
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      Print("[SKIP] Algo Trading is disabled in MT5 terminal or EA properties.");
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, "ALGO_DISABLED", sigDir);
      return;
   }

   // 11. Compute SL & TP distances
   double slDist = 0.0;
   double tpDist = 0.0;
   if(InpSLTPMode == SLTP_ATR)
   {
      if(ltfATR[1] <= 0.0) return;
      slDist = ltfATR[1] * InpATRMultiplierSL;
      tpDist = ltfATR[1] * InpATRMultiplierTP;
   }
   else
   {
      slDist = InpFixedSLPips * g_pipSize;
      tpDist = InpFixedTPPips * g_pipSize;
   }

   double minStopDist = GetBrokerMinStopDistance();
   if(slDist < minStopDist) slDist = minStopDist;
   if(tpDist < minStopDist) tpDist = minStopDist;

   // 12. Absolute spread + spread-to-SL ratio guard
   double spreadPips = GetCurrentSpreadPips();
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                  "SPREAD_TOO_WIDE", StringFormat("%s %.2fp > %.2fp", sigDir, spreadPips, InpMaxSpreadPips),
                                  StringFormat("{\"signal\":\"%s\",\"spread_pips\":%.2f,\"max_spread\":%.2f}", sigDir, spreadPips, InpMaxSpreadPips));
      return;
   }

   double slPips = (g_pipSize > 0.0) ? (slDist / g_pipSize) : 0.0;
   if(InpMaxSpreadToSLPct > 0.0 && slPips > 0.0)
   {
      double spreadPct = (spreadPips / slPips) * 100.0;
      if(spreadPct > InpMaxSpreadToSLPct)
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                     "SPREAD_SL_RATIO", StringFormat("%s %.1f%% > %.1f%%", sigDir, spreadPct, InpMaxSpreadToSLPct),
                                     StringFormat("{\"signal\":\"%s\",\"spread_pips\":%.2f,\"sl_pips\":%.2f,\"ratio_pct\":%.1f}",
                                                  sigDir, spreadPips, slPips, spreadPct));
         return;
      }
   }

   // 13. Calculate lot size & submit order
   double lots = CalculateLotSize(slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, "LOT_SIZE_ZERO", sigDir);
      return;
   }

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string featJson = StringFormat(
      "{\"strategy_family\":\"MTF_TrendPullback\",\"trend_tf\":\"%s\",\"trigger_mode\":\"%s\","
      "\"htf_bias\":%d,\"htf_adx\":%.2f,\"ltf_fast\":%.*f,\"ltf_slow\":%.*f,\"ltf_rsi\":%.2f,"
      "\"atr_pips\":%.2f,\"trades_today\":%d}",
      EnumToString(InpTrendTF), EnumToString(InpTriggerMode),
      htfBias, htfADXVal, digits, ltfFast[1], digits, ltfSlow[1], ltfRSI[1], atrPips, tradesToday);

   if(ExecuteEntry(signal, lots, slDist, tpDist, featJson))
      g_lastEntryBarTime = g_lastBarTime;
}

//+------------------------------------------------------------------+
//| Evaluate Higher-Timeframe (H1/H4) 20/50/200 + ADX Bias           |
//| Returns: +1 Bullish, -1 Bearish, 0 Neutral/Flat                  |
//+------------------------------------------------------------------+
int EvaluateHTFBias(double &outADX)
{
   outADX = 0.0;

   double hFast[], hSlow[], hTrend[], hADX[], hPlusDI[], hMinusDI[];
   ArraySetAsSeries(hFast,    true);
   ArraySetAsSeries(hSlow,    true);
   ArraySetAsSeries(hTrend,   true);
   ArraySetAsSeries(hADX,     true);
   ArraySetAsSeries(hPlusDI,  true);
   ArraySetAsSeries(hMinusDI, true);

   if(CopyBuffer(g_hHTFFast,  0, 0, 3, hFast)    < 3 ||
      CopyBuffer(g_hHTFSlow,  0, 0, 3, hSlow)    < 3 ||
      CopyBuffer(g_hHTFTrend, 0, 0, 3, hTrend)   < 3 ||
      CopyBuffer(g_hHTFADX,   0, 0, 3, hADX)     < 3 ||
      CopyBuffer(g_hHTFADX,   1, 0, 3, hPlusDI)  < 3 ||
      CopyBuffer(g_hHTFADX,   2, 0, 3, hMinusDI) < 3)
   {
      return(0);
   }

   outADX = hADX[1];
   double hClose1 = iClose(_Symbol, InpTrendTF, 1);
   if(hClose1 <= 0.0)
      return(0);

   if(InpHTFUseADX && hADX[1] < InpHTFMinADX)
      return(0);

   bool bullStack = (hFast[1] > hSlow[1]) && (hSlow[1] > hTrend[1]);
   bool bearStack = (hFast[1] < hSlow[1]) && (hSlow[1] < hTrend[1]);

   if(bullStack)
   {
      if(InpHTFRequireCloseVsSlow && hClose1 <= hSlow[1])     return(0);
      if(InpHTFRequireFastSlope   && hFast[1] <= hFast[2])    return(0);
      if(InpHTFRequireDI          && hPlusDI[1] <= hMinusDI[1]) return(0);
      return(1);
   }

   if(bearStack)
   {
      if(InpHTFRequireCloseVsSlow && hClose1 >= hSlow[1])     return(0);
      if(InpHTFRequireFastSlope   && hFast[1] >= hFast[2])    return(0);
      if(InpHTFRequireDI          && hMinusDI[1] <= hPlusDI[1]) return(0);
      return(-1);
   }

   return(0);
}

//+------------------------------------------------------------------+
//| Read Execution-Timeframe (M5/M15) dynamic series buffers         |
//+------------------------------------------------------------------+
bool ReadLTFBuffers(double &fast[], double &slow[], double &rsi[], double &atr[])
{
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(rsi,  true);
   ArraySetAsSeries(atr,  true);

   if(CopyBuffer(g_hLTFFast, 0, 0, 3, fast) < 3 ||
      CopyBuffer(g_hLTFSlow, 0, 0, 3, slow) < 3 ||
      CopyBuffer(g_hLTFRSI,  0, 0, 3, rsi)  < 3 ||
      CopyBuffer(g_hLTFATR,  0, 0, 3, atr)  < 3)
   {
      return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| Evaluate LTF Entry Trigger strictly aligned with HTF bias        |
//+------------------------------------------------------------------+
int EvaluateLTFTrigger(const int htfBias, const double &fast[], const double &slow[],
                       const double &rsi[], const double atr1)
{
   double open1  = iOpen(_Symbol, _Period, 1);
   double high1  = iHigh(_Symbol, _Period, 1);
   double low1   = iLow(_Symbol, _Period, 1);
   double close1 = iClose(_Symbol, _Period, 1);
   double high2  = iHigh(_Symbol, _Period, 2);
   double low2   = iLow(_Symbol, _Period, 2);

   if(close1 <= 0.0 || open1 <= 0.0)
      return(0);

   // 1. Pullback-to-Fast-EMA + RSI Dip + Rejection Close
   if(InpTriggerMode == TRIGGER_PULLBACK_RSI || InpTriggerMode == TRIGGER_PULLBACK_OR_X)
   {
      double body = MathAbs(close1 - open1);
      bool bodyOK = (InpMinCandleBodyATR <= 0.0) || (body >= atr1 * InpMinCandleBodyATR);

      if(htfBias > 0 && bodyOK)
      {
         bool touchedFast = (low1 <= fast[1]) || (low2 <= fast[2]);
         bool aboveSlow   = !InpRespectLTFSlowMA || (close1 > slow[1] && fast[1] >= slow[1]);
         bool rsiDipped   = !InpUseRSIPullback   || (rsi[1] <= InpRSIBuyMax || rsi[2] <= InpRSIBuyMax);
         bool bullReject  = (close1 > fast[1]) && (close1 > open1);

         if(touchedFast && aboveSlow && rsiDipped && bullReject)
            return(1);
      }
      else if(htfBias < 0 && bodyOK)
      {
         bool touchedFast = (high1 >= fast[1]) || (high2 >= fast[2]);
         bool belowSlow   = !InpRespectLTFSlowMA || (close1 < slow[1] && fast[1] <= slow[1]);
         bool rsiBounced  = !InpUseRSIPullback   || (rsi[1] >= InpRSISellMin || rsi[2] >= InpRSISellMin);
         bool bearReject  = (close1 < fast[1]) && (close1 < open1);

         if(touchedFast && belowSlow && rsiBounced && bearReject)
            return(-1);
      }
   }

   // 2. LTF Fast/Slow EMA Crossover strictly in HTF trend direction
   if(InpTriggerMode == TRIGGER_LTF_EMA_CROSS || InpTriggerMode == TRIGGER_PULLBACK_OR_X)
   {
      bool crossUp   = (fast[2] <= slow[2]) && (fast[1] > slow[1]);
      bool crossDown = (fast[2] >= slow[2]) && (fast[1] < slow[1]);

      if(htfBias > 0 && crossUp)   return(1);
      if(htfBias < 0 && crossDown) return(-1);
   }

   return(0);
}

//+------------------------------------------------------------------+
//| Execute Buy/Sell market order with SL/TP and margin guard        |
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

   double marginRequired = 0.0;
   if(!OrderCalcMargin(orderType, _Symbol, lots, entryPrice, marginRequired))
      return(false);

   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(marginRequired > freeMargin * 0.85)
   {
      PrintFormat("[SKIP] Insufficient free margin (need=%.2f, free=%.2f).", marginRequired, freeMargin);
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
                                  "MARGIN_INSUFFICIENT", StringFormat("need=%.2f free=%.2f", marginRequired, freeMargin));
      return(false);
   }

   g_trade.SetTypeFillingBySymbol(_Symbol);
   bool ok = (signal > 0)
             ? g_trade.Buy(lots, _Symbol, ask, slPrice, tpPrice, InpTradeComment)
             : g_trade.Sell(lots, _Symbol, bid, slPrice, tpPrice, InpTradeComment);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      PrintFormat("[ORDER OK] %s %.2f %s @ %.*f | SL=%.*f | TP=%.*f | Retcode=%u (%s)",
                  (signal > 0 ? "BUY" : "SELL"), lots, _Symbol, digits, fillP, digits, slPrice, digits, tpPrice,
                  g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      BotBridge_LogTradeOpen(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, tk,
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
   BotBridge_LogOrderError(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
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
         return(0.0);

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

   return(NormalizeDouble(stepped, GetVolumeDigits(volStep)));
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

   double atrDist = g_lastATR;
   if(InpTrailMode == TRAIL_ATR && atrDist <= 0.0)
   {
      double atrBuf[];
      ArraySetAsSeries(atrBuf, true);
      if(CopyBuffer(g_hLTFATR, 0, 0, 2, atrBuf) >= 2)
      {
         atrDist = atrBuf[1];
         g_lastATR = atrDist;
      }
   }
   if(InpTrailMode == TRAIL_ATR && atrDist <= 0.0)
      return;

   double beTriggerDist  = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpBETriggerATR)  : (InpBETriggerPips * g_pipSize);
   double beLockDist     = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpBELockATR)     : (InpBELockPips * g_pipSize);
   double trailStartDist = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpTrailStartATR) : (InpTrailStopPips * g_pipSize);
   double trailDist      = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpTrailDistATR)  : (InpTrailStopPips * g_pipSize);
   double trailStepDist  = (InpTrailMode == TRAIL_ATR) ? (atrDist * InpTrailStepATR)  : (InpTrailStepPips * g_pipSize);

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
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED"),
                                        InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, ticket, "BUY",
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
               BotBridge_LogTradeManage(isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED"),
                                        InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, ticket, "SELL",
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
//| Close all open positions for this symbol & magic                 |
//+------------------------------------------------------------------+
void CloseAllOwnSymbolPositions(const string reason)
{
   if(CountSymbolPositions() == 0)
      return;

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

      string dirStr = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      double vol = PositionGetDouble(POSITION_VOLUME);
      double prof = PositionGetDouble(POSITION_PROFIT);
      if(g_trade.PositionClose(ticket))
      {
         PrintFormat("[CLOSE OK] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period,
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
         datetime nowT = TimeCurrent();
         if((nowT - g_lastCloseFailLog) >= 3600)
         {
            g_lastCloseFailLog = nowT;
            PrintFormat("[CLOSE FAILED] Ticket=%I64u | Retcode=%u (%s)",
                        ticket, rc, g_trade.ResultRetcodeDescription());
         }
         BotBridge_LogOrderError(InpMagicNumber, "MTF_TrendPullback_EA", _Symbol, _Period, dirStr,
                                 rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, vol, 0.0, 0.0, "SESSION_EXIT: " + reason);
      }
   }
}

//+------------------------------------------------------------------+
//| Count open positions for this symbol & magic                     |
//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
//| Count open positions across ALL symbols for this EA magic        |
//+------------------------------------------------------------------+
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
//| Restart-safe daily trade count & trailing consecutive losses     |
//+------------------------------------------------------------------+
void GetDailySymbolStats(int &outTradesToday, int &outConsecLosses)
{
   outTradesToday  = 0;
   outConsecLosses = 0;

   datetime dayStart = GetServerDayStart();
   if(!HistorySelect(dayStart, TimeCurrent()))
      return;

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket == 0) continue;
      if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != InpMagicNumber) continue;

      long entry = HistoryDealGetInteger(dealTicket, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
      {
         outTradesToday++;
      }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(dealTicket, DEAL_PROFIT)
                    + HistoryDealGetDouble(dealTicket, DEAL_SWAP)
                    + HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
         if(net < 0.0)
            outConsecLosses++;
         else if(net > 0.0)
            outConsecLosses = 0;
      }
   }
}

//+------------------------------------------------------------------+
//| Account-wide Daily Loss Circuit Breaker (restart-safe)           |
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
   if(dayStartBal <= 0.0)
      return(false);

   outDailyPnLPct = ((realizedToday + floatingPnL) / dayStartBal) * 100.0;
   return(outDailyPnLPct <= -InpMaxDailyLossPct);
}

//+------------------------------------------------------------------+
//| Helper: Midnight timestamp of current broker server day          |
//+------------------------------------------------------------------+
datetime GetServerDayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return(StructToTime(dt));
}

//+------------------------------------------------------------------+
//| Check London/NY session & Friday cutoff                          |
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
   double htfADX = 0.0;
   int htfBias = EvaluateHTFBias(htfADX);
   string biasStr = (htfBias > 0) ? "BULL" : ((htfBias < 0) ? "BEAR" : "FLAT");

   double ltfFast[], ltfSlow[], ltfRSI[], ltfATR[];
   if(!ReadLTFBuffers(ltfFast, ltfSlow, ltfRSI, ltfATR))
      return;

   int tradesToday = 0, consecLosses = 0;
   GetDailySymbolStats(tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.00 [%s] | %s %s (HTF=%s: %s, ADX=%.1f)\n"
      "LTF EMA(%d/%d): %.*f / %.*f | RSI(%d): %.1f | ATR: %.1f pips\n"
      "Spread: %.1f pips | Trades Today: %d/%d | Consec Loss: %d/%d\n"
      "Open (Sym/Port): %d/%d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period), EnumToString(InpTrendTF), biasStr, htfADX,
      InpLTFFastPeriod, InpLTFSlowPeriod, digits, ltfFast[1], digits, ltfSlow[1], InpLTFRSIPeriod, ltfRSI[1],
      (g_pipSize > 0.0 ? ltfATR[1] / g_pipSize : 0.0),
      GetCurrentSpreadPips(), tradesToday, InpMaxTradesPerDay, consecLosses, InpMaxConsecLossesDay,
      CountSymbolPositions(), CountPortfolioPositions(), dailyPnLPct,
      (BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]" : (g_dailyHalted ? "[HALTED]" : (IsWithinTradingWindow() ? "[ACTIVE]" : "[OFF-SESSION]")))
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
