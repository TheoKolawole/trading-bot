//+------------------------------------------------------------------+
//|                                       BollingerRSI_MeanRev_EA.mq5|
//|    Regime-Filtered Bollinger Bands + RSI + Low-ADX Mean Reversion|
//|                                    Designed for MT5 (Wine / VPS) |
//+------------------------------------------------------------------+
#property copyright "Trading Bot Project"
#property version   "1.00"
#property description "Regime-filtered Mean-Reversion EA: Bollinger Band excursion + RSI extreme + Low-ADX"
#property description "range filter, news-impulse & macro-slope guards, rollover blackout, dynamic Middle-Band"
#property description "reversion exit, max-bar Time-Stop, and demo-first safety lock."

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_MR_ENTRY_MODE
{
   MR_ENTRY_BAND_REENTRY   = 0, // Outer-Band Excursion + Closed Re-Entry Inside Band
   MR_ENTRY_WICK_REJECTION = 1  // Outer-Band Pierce + Rejection Wick Ratio
};

enum ENUM_MR_SL_MODE
{
   MR_SL_ATR_MULTIPLE  = 0, // ATR Multiple Beyond Entry
   MR_SL_SWING_EXTREME = 1  // Beyond Recent 2-Bar Extreme + Buffer (Clamped)
};

enum ENUM_MR_TP_MODE
{
   MR_TP_DYNAMIC_MIDBAND = 0, // Dynamic Reversion to Live Bollinger Middle Band
   MR_TP_OPPOSITE_BAND   = 1, // Dynamic Reversion to Live Opposite Bollinger Band (+ Mid BE)
   MR_TP_FIXED_ATR       = 2  // Fixed ATR Multiple Target
};

enum ENUM_LOT_MODE
{
   LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   LOT_FIXED        = 1  // Fixed Lot Size
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Bollinger Bands & RSI Mean-Reversion Signal ==="
input ENUM_MR_ENTRY_MODE InpEntryMode             = MR_ENTRY_BAND_REENTRY;   // Entry Confirmation Mode
input int                InpBBPeriod              = 20;                      // Bollinger Bands Period
input double             InpBBDeviation           = 2.0;                     // Bollinger Bands StdDev Multiplier
input ENUM_APPLIED_PRICE InpAppliedPrice          = PRICE_CLOSE;             // Applied Price
input int                InpRSIPeriod             = 14;                      // RSI Period
input double             InpRSIOversold           = 30.0;                    // Buy Oversold RSI Threshold (<=)
input double             InpRSIOverbought         = 70.0;                    // Sell Overbought RSI Threshold (>=)
input double             InpMinWickRatio          = 0.35;                    // Wick Mode: Min Rejection Wick / Range Ratio
input int                InpCooldownBars          = 4;                       // Min Bars Between Entries on Same Symbol

input group "=== 2. Low-ADX Range Regime & Anti-Breakout Guards ==="
input bool               InpUseADXRangeFilter     = true;                    // Require Non-Trending ADX Regime
input int                InpADXPeriod             = 14;                      // ADX Period
input double             InpMaxADX                = 23.0;                    // Maximum ADX Allowed for Range Entry
input bool               InpBlockRisingADX        = true;                    // Block Entry if ADX Surging Sharply
input double             InpMaxADXSurge           = 4.0;                     // Max Allowed ADX Increase Over 2 Bars
input double             InpMinBandWidthATR       = 1.8;                     // Min Bollinger Width (x ATR, Skip Micro-Squeeze)
input double             InpMaxBandWidthATR       = 6.5;                     // Max Bollinger Width (x ATR, Skip Breakout Explosion)
input double             InpMaxSignalCandleATR    = 2.5;                     // News Guard: Block if Signal Bar Range > X * ATR
input bool               InpUseMacroSlopeGuard    = true;                    // Guard Against Strong 200-EMA Macro Drift
input int                InpMacroMAPeriod         = 200;                     // Macro EMA Period
input int                InpMacroSlopeBars        = 10;                      // Lookback Bars for Macro EMA Slope
input double             InpMaxMacroSlopeATR      = 1.5;                     // Max Macro EMA Drift Over Slope Window (x ATR)
input double             InpMaxDistFromMacroATR   = 6.0;                     // Max Price Distance From 200 EMA (x ATR, 0 = Off)

input group "=== 3. Stop Loss, Dynamic Mean Exit & Time-Stop ==="
input ENUM_MR_SL_MODE    InpSLMode                = MR_SL_ATR_MULTIPLE;      // Stop Loss Mode
input int                InpATRPeriod             = 14;                      // ATR Period
input double             InpATRMultiplierSL       = 1.8;                     // Stop Loss ATR Multiplier
input double             InpSwingBufferPips       = 4.0;                     // Swing SL Mode: Buffer Beyond 2-Bar Extreme (Pips)
input double             InpMinSLPips             = 10.0;                    // Minimum Stop Loss Clamp (Pips)
input double             InpMaxSLPips             = 50.0;                    // Maximum Stop Loss Clamp (Pips)
input ENUM_MR_TP_MODE    InpTPMode                = MR_TP_DYNAMIC_MIDBAND;   // Take Profit / Mean Target Mode
input double             InpATRMultiplierTP       = 2.0;                     // Fixed ATR TP Multiplier (or Hard Fallback Ceiling)
input double             InpMinTargetPips         = 6.0;                     // Minimum Initial Distance to Mean Target (Pips)
input bool               InpLockBEAtMidBand       = true;                    // Opposite-Band Mode: Lock Break-Even at Mid-Band
input double             InpBELockPips            = 1.0;                     // Locked Break-Even Profit (Pips)
input int                InpMaxHoldBars           = 20;                      // Time-Stop: Close Stale Trade After N Bars (0 = Off)

input group "=== 4. Position Sizing, Spread & Risk Controls ==="
input ENUM_LOT_MODE      InpLotMode               = LOT_RISK_PERCENT;        // Position Sizing Mode
input double             InpRiskPercent           = 0.75;                    // Risk Per Trade (% Equity)
input double             InpFixedLots             = 0.01;                    // Fixed Lot Size
input double             InpMaxLotSize            = 3.0;                     // Maximum Allowed Lot Size
input double             InpMaxSpreadPips         = 2.0;                     // Max Absolute Spread (Pips, 0 = Off)
input double             InpMaxSpreadToTargetPct  = 22.0;                    // Max Spread as % of Initial Target Distance (0 = Off)
input int                InpMaxTradesPerDay       = 3;                       // Max Entries Per Day on This Symbol (0 = Unlimited)
input int                InpMaxConsecLossesDay    = 2;                       // Pause Symbol for Day After N Consecutive Losses
input int                InpMaxPortfolioPositions = 4;                       // Max Simultaneous Open Positions (This Magic)
input double             InpMaxDailyLossPct       = 2.5;                     // Account Daily Loss Circuit Breaker (%, 0 = Off)
input ulong              InpMaxSlippagePoints     = 15;                      // Max Slippage (Points)

input group "=== 5. Session, Rollover Blackout & Safety Guards ==="
input bool               InpUseSessionFilter      = false;                   // Enable Trading Session Filter (Server Time)
input int                InpSessionStartHour      = 1;                       // Session Start Hour (0-23, supports overnight wrap)
input int                InpSessionEndHour        = 22;                      // Session End Hour (0-23)
input bool               InpCloseAtSessionEnd     = false;                   // Flatten Open Range Trades Outside Session
input bool               InpUseRolloverPause      = true;                    // Block Trades & Tick-Closes During Rollover Spreads
input int                InpRolloverStartHour     = 23;                      // Rollover Blackout Start Hour (0-23)
input int                InpRolloverEndHour       = 1;                       // Rollover Blackout End Hour (0-23)
input bool               InpAvoidFridayLateEntry  = true;                    // Block New Entries Late Friday
input int                InpFridayCutoffHour      = 17;                      // Friday Cutoff Hour (Server Time)
input bool               InpAllowLiveTrading      = false;                   // SAFETY: Allow Real/Live Account Trading
input ulong              InpMagicNumber           = 730300;                  // EA Magic Number
input string             InpTradeComment          = "BB_RSI_MeanRev";        // Order Comment
input bool               InpShowChartHUD          = true;                    // Display Status HUD on Chart
input string             InpTesterEquityFile      = "";                      // Strategy Tester Equity CSV Filename (Empty=Off)

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade   g_trade;
int      g_hBands   = INVALID_HANDLE;
int      g_hRSI     = INVALID_HANDLE;
int      g_hADX     = INVALID_HANDLE;
int      g_hATR     = INVALID_HANDLE;
int      g_hMacroMA = INVALID_HANDLE;

datetime g_lastBarTime      = 0;
datetime g_lastHudTime      = 0;
datetime g_lastEntryBarTime = 0;
double   g_liveMidBand      = 0.0;
double   g_liveUpperBand    = 0.0;
double   g_liveLowerBand    = 0.0;
double   g_lastATR          = 0.0;
double   g_pipSize          = 0.0;
bool     g_dailyHalted      = false;
int      g_eqCsvHandle      = INVALID_HANDLE;
datetime g_lastEqBucketTime = 0;
bool     g_timerSet         = false;
datetime g_closedBackoffUntil = 0;
datetime g_lastClosedLogTime  = 0;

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

   if(InpBBPeriod < 5 || InpBBDeviation <= 0.5 || InpRSIPeriod < 2 || InpADXPeriod < 2 || InpATRPeriod < 2)
   {
      Print("[CONFIG ERROR] Invalid Bollinger, RSI, ADX, or ATR parameters.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpRSIOversold <= 0.0 || InpRSIOversold >= 50.0 || InpRSIOverbought <= 50.0 || InpRSIOverbought >= 100.0)
   {
      Print("[CONFIG ERROR] Require 0 < InpRSIOversold < 50 < InpRSIOverbought < 100.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMinSLPips <= 0.0 || InpMaxSLPips < InpMinSLPips)
   {
      Print("[CONFIG ERROR] Require 0 < InpMinSLPips <= InpMaxSLPips.");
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

   g_pipSize    = BotBridge_PipSize(_Symbol);

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpMaxSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);

   g_hBands   = iBands(_Symbol, _Period, InpBBPeriod, 0, InpBBDeviation, InpAppliedPrice);
   g_hRSI     = iRSI(_Symbol, _Period, InpRSIPeriod, InpAppliedPrice);
   g_hADX     = iADX(_Symbol, _Period, InpADXPeriod);
   g_hATR     = iATR(_Symbol, _Period, InpATRPeriod);
   g_hMacroMA = iMA(_Symbol, _Period, InpMacroMAPeriod, 0, MODE_EMA, PRICE_CLOSE);

   if(g_hBands == INVALID_HANDLE || g_hRSI == INVALID_HANDLE || g_hADX == INVALID_HANDLE ||
      g_hATR == INVALID_HANDLE || g_hMacroMA == INVALID_HANDLE)
   {
      PrintFormat("[INIT ERROR] Failed to create indicator handles. LastError=%d", GetLastError());
      ReleaseIndicators();
      return(INIT_FAILED);
   }

   RefreshBandCache();
   g_lastBarTime = iTime(_Symbol, _Period, 0);

   g_eqCsvHandle = INVALID_HANDLE;
   g_lastEqBucketTime = 0;
   g_timerSet = false;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION) && StringLen(InpTesterEquityFile) > 0)
   {
      g_eqCsvHandle = FileOpen(InpTesterEquityFile, FILE_WRITE | FILE_CSV | FILE_ANSI, ',');
      if(g_eqCsvHandle != INVALID_HANDLE)
      {
         FileWrite(g_eqCsvHandle, "time", "balance", "equity");
         g_timerSet = EventSetTimer(60);
      }
      else
         PrintFormat("[TESTER WARN] Cannot open equity CSV '%s' (err=%d)", InpTesterEquityFile, GetLastError());
   }

   PrintFormat("[INIT OK] %s v1.00 on %s (%s) | BB(%d, %.1f) | RSI(%d: %.0f/%.0f) | MaxADX=%.1f | TP=%s | Magic=%I64u",
               InpTradeComment, _Symbol, EnumToString(_Period),
               InpBBPeriod, InpBBDeviation, InpRSIPeriod, InpRSIOversold, InpRSIOverbought,
               InpMaxADX, EnumToString(InpTPMode), InpMagicNumber);
   BotBridge_SyncControlFromDisk(false);
   BotBridge_Heartbeat(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                       "ACTIVE", InpTradeComment, GetCurrentSpreadPips(), 0.0, true);
   BotBridge_LogLifecycle("EA_STARTED", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                          StringFormat("%s | BB(%d,%.1f) RSI(%d) | MaxADX=%.1f | TP=%s | Risk=%.2f%%",
                                       InpTradeComment, InpBBPeriod, InpBBDeviation, InpRSIPeriod,
                                       InpMaxADX, EnumToString(InpTPMode), InpRiskPercent),
                          StringFormat("{\"comment\":\"%s\",\"entry_mode\":\"%s\",\"tp_mode\":\"%s\",\"sl_mode\":\"%s\","
                                       "\"bb_period\":%d,\"bb_dev\":%.1f,\"rsi_period\":%d,\"rsi_os\":%.1f,\"rsi_ob\":%.1f,"
                                       "\"max_adx\":%.1f,\"max_hold_bars\":%d,\"risk_pct\":%.2f,\"max_daily_loss_pct\":%.2f}",
                                       BotBridge_JsonEscape(InpTradeComment), EnumToString(InpEntryMode),
                                       EnumToString(InpTPMode), EnumToString(InpSLMode),
                                       InpBBPeriod, InpBBDeviation, InpRSIPeriod, InpRSIOversold, InpRSIOverbought,
                                       InpMaxADX, InpMaxHoldBars, InpRiskPercent, InpMaxDailyLossPct));

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_timerSet)
   {
      EventKillTimer();
      g_timerSet = false;
   }
   if(g_eqCsvHandle != INVALID_HANDLE)
   {
      datetime finalT = TimeCurrent();
      if(finalT > g_lastEqBucketTime)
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
   BotBridge_LogLifecycle("EA_STOPPED", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                          StringFormat("%s stopped (reason=%d)", InpTradeComment, reason),
                          StringFormat("{\"deinit_reason\":%d}", reason));
   PrintFormat("[DEINIT] %s stopped. Reason=%d", InpTradeComment, reason);
}

void ReleaseIndicators()
{
   if(g_hBands   != INVALID_HANDLE) { IndicatorRelease(g_hBands);   g_hBands   = INVALID_HANDLE; }
   if(g_hRSI     != INVALID_HANDLE) { IndicatorRelease(g_hRSI);     g_hRSI     = INVALID_HANDLE; }
   if(g_hADX     != INVALID_HANDLE) { IndicatorRelease(g_hADX);     g_hADX     = INVALID_HANDLE; }
   if(g_hATR     != INVALID_HANDLE) { IndicatorRelease(g_hATR);     g_hATR     = INVALID_HANDLE; }
   if(g_hMacroMA != INVALID_HANDLE) { IndicatorRelease(g_hMacroMA); g_hMacroMA = INVALID_HANDLE; }
}

void RecordTesterEquityIfNewBucket()
{
   if(g_eqCsvHandle == INVALID_HANDLE) return;
   datetime nowT = TimeCurrent();
   if(nowT <= 0) return;
   datetime bucket = (nowT / 900) * 900;
   if(bucket == 0 || bucket == g_lastEqBucketTime) return;
   g_lastEqBucketTime = bucket;
   FileWrite(g_eqCsvHandle, TimeToString(bucket, TIME_DATE | TIME_MINUTES),
             DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
             DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2));
}

void OnTimer()
{
   RecordTesterEquityIfNewBucket();
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   RecordTesterEquityIfNewBucket();
   int minBars = MathMax(InpMacroMAPeriod + InpMacroSlopeBars + 5, InpBBPeriod + 10);
   if(Bars(_Symbol, _Period) < minBars)
      return;

   bool inRollover = IsInRolloverBlackout();

   // 1. Optional session-end flat protection (e.g., close quiet Asian range trades before London open)
   if(InpCloseAtSessionEnd && InpUseSessionFilter && !IsWithinSessionWindow() && !inRollover)
   {
      if(CountSymbolPositions() > 0)
         CloseOwnPositions("Session-end flat protection");
   }

   // 2. Dynamic Middle-Band / Opposite-Band reversion exit on active positions
   if(!inRollover && CountSymbolPositions() > 0)
      ManageDynamicMeanExits();

   // 3. New closed bar check
   datetime currentBarTime = iTime(_Symbol, _Period, 0);
   if(currentBarTime == 0)
      return;

   if(g_lastBarTime == 0)
   {
      g_lastBarTime = currentBarTime;
      RefreshBandCache();
      return;
   }

   if(currentBarTime != g_lastBarTime)
   {
      g_lastBarTime = currentBarTime;
      RefreshBandCache();
      OnNewBar(currentBarTime, inRollover);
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
      BotBridge_Heartbeat(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                          (g_dailyHalted ? "HALTED" : (inRollover ? "ROLLOVER" : (IsWithinSessionWindow() ? "ACTIVE" : "OFF_SESSION"))),
                          InpTradeComment, GetCurrentSpreadPips(), g_lastATR);
}

//+------------------------------------------------------------------+
//| Refresh cached closed-bar Bollinger Band & ATR levels            |
//+------------------------------------------------------------------+
bool RefreshBandCache()
{
   double mid[], up[], lo[], atr[];
   ArraySetAsSeries(mid, true);
   ArraySetAsSeries(up,  true);
   ArraySetAsSeries(lo,  true);
   ArraySetAsSeries(atr, true);

   if(CopyBuffer(g_hBands, 0, 0, 3, mid) < 2 ||
      CopyBuffer(g_hBands, 1, 0, 3, up)  < 2 ||
      CopyBuffer(g_hBands, 2, 0, 3, lo)  < 2 ||
      CopyBuffer(g_hATR,   0, 0, 3, atr) < 2)
      return(false);

   g_liveMidBand   = mid[1];
   g_liveUpperBand = up[1];
   g_liveLowerBand = lo[1];
   g_lastATR       = atr[1];
   return(true);
}

//+------------------------------------------------------------------+
//| Manage dynamic mean-reversion target & mid-band break-even       |
//+------------------------------------------------------------------+
void ManageDynamicMeanExits()
{
   if(!IsSymbolTradableAndFresh(_Symbol) || TimeCurrent() < g_closedBackoffUntil)
      return;

   if(g_liveMidBand <= 0.0)
   {
      if(!RefreshBandCache())
         return;
   }

   int    digits  = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double ask     = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minStop = GetBrokerMinStopDistance();
   double freeze  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);

   // Skip tick closes if spread temporarily spiked beyond 2x MaxSpreadPips
   double spreadPips = GetCurrentSpreadPips();
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips * 2.0)
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   posType   = PositionGetInteger(POSITION_TYPE);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL     = PositionGetDouble(POSITION_SL);
      double curTP     = PositionGetDouble(POSITION_TP);

      if(InpTPMode == MR_TP_DYNAMIC_MIDBAND)
      {
         if(posType == POSITION_TYPE_BUY && bid >= g_liveMidBand)
         {
            double prof = PositionGetDouble(POSITION_PROFIT);
            if(g_trade.PositionClose(ticket))
               BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                        ticket, "BUY", "Dynamic Mid-Band TP Reached",
                                        StringFormat("{\"ticket\":%I64u,\"mid_band\":%.*f,\"bid\":%.*f,\"floating_pnl\":%.2f}",
                                                     ticket, digits, g_liveMidBand, digits, bid, prof));
            else
            {
               uint rc = g_trade.ResultRetcode();
               if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
               {
                  HandleMarketClosedRetcode("CLOSE_MIDBAND", rc, g_trade.ResultRetcodeDescription());
                  return;
               }
            }
         }
         else if(posType == POSITION_TYPE_SELL && ask <= g_liveMidBand)
         {
            double prof = PositionGetDouble(POSITION_PROFIT);
            if(g_trade.PositionClose(ticket))
               BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                        ticket, "SELL", "Dynamic Mid-Band TP Reached",
                                        StringFormat("{\"ticket\":%I64u,\"mid_band\":%.*f,\"ask\":%.*f,\"floating_pnl\":%.2f}",
                                                     ticket, digits, g_liveMidBand, digits, ask, prof));
            else
            {
               uint rc = g_trade.ResultRetcode();
               if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
               {
                  HandleMarketClosedRetcode("CLOSE_MIDBAND", rc, g_trade.ResultRetcodeDescription());
                  return;
               }
            }
         }
      }
      else if(InpTPMode == MR_TP_OPPOSITE_BAND)
      {
         if(posType == POSITION_TYPE_BUY)
         {
            if(g_liveUpperBand > 0.0 && bid >= g_liveUpperBand)
            {
               double prof = PositionGetDouble(POSITION_PROFIT);
               if(g_trade.PositionClose(ticket))
                  BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                           ticket, "BUY", "Opposite Upper-Band TP Reached",
                                           StringFormat("{\"ticket\":%I64u,\"upper_band\":%.*f,\"bid\":%.*f,\"floating_pnl\":%.2f}",
                                                        ticket, digits, g_liveUpperBand, digits, bid, prof));
               else
               {
                  uint rc = g_trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                  {
                     HandleMarketClosedRetcode("CLOSE_OPPBAND", rc, g_trade.ResultRetcodeDescription());
                     return;
                  }
               }
               continue;
            }
            if(InpLockBEAtMidBand && bid >= g_liveMidBand)
            {
               double beSL = NormalizeDouble(openPrice + InpBELockPips * g_pipSize, digits);
               if(beSL > curSL + _Point && (bid - beSL) >= minStop && (curSL == 0.0 || MathAbs(bid - curSL) > freeze))
               {
                  if(g_trade.PositionModify(ticket, beSL, curTP))
                     BotBridge_LogTradeManage("TRADE_BE_MOVED", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                              ticket, "BUY", StringFormat("Mid-Band BE Lock %.*f -> %.*f", digits, curSL, digits, beSL),
                                              StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f}", ticket, digits, curSL, digits, beSL));
                  else
                  {
                     uint rc = g_trade.ResultRetcode();
                     if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                     {
                        HandleMarketClosedRetcode("BE_MODIFY", rc, g_trade.ResultRetcodeDescription());
                        return;
                     }
                  }
               }
            }
         }
         else if(posType == POSITION_TYPE_SELL)
         {
            if(g_liveLowerBand > 0.0 && ask <= g_liveLowerBand)
            {
               double prof = PositionGetDouble(POSITION_PROFIT);
               if(g_trade.PositionClose(ticket))
                  BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                           ticket, "SELL", "Opposite Lower-Band TP Reached",
                                           StringFormat("{\"ticket\":%I64u,\"lower_band\":%.*f,\"ask\":%.*f,\"floating_pnl\":%.2f}",
                                                        ticket, digits, g_liveLowerBand, digits, ask, prof));
               else
               {
                  uint rc = g_trade.ResultRetcode();
                  if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                  {
                     HandleMarketClosedRetcode("CLOSE_OPPBAND", rc, g_trade.ResultRetcodeDescription());
                     return;
                  }
               }
               continue;
            }
            if(InpLockBEAtMidBand && ask <= g_liveMidBand)
            {
               double beSL = NormalizeDouble(openPrice - InpBELockPips * g_pipSize, digits);
               if((curSL == 0.0 || beSL < curSL - _Point) && (beSL - ask) >= minStop &&
                  (curSL == 0.0 || MathAbs(curSL - ask) > freeze))
               {
                  if(g_trade.PositionModify(ticket, beSL, curTP))
                     BotBridge_LogTradeManage("TRADE_BE_MOVED", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                              ticket, "SELL", StringFormat("Mid-Band BE Lock %.*f -> %.*f", digits, curSL, digits, beSL),
                                              StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f}", ticket, digits, curSL, digits, beSL));
                  else
                  {
                     uint rc = g_trade.ResultRetcode();
                     if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
                     {
                        HandleMarketClosedRetcode("BE_MODIFY", rc, g_trade.ResultRetcodeDescription());
                        return;
                     }
                  }
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Closed-bar signal evaluation & Time-Stop enforcement             |
//+------------------------------------------------------------------+
void OnNewBar(const datetime currentBarTime, const bool inRollover)
{
   // 1. Time-Stop: close stagnant mean-reversion positions held >= InpMaxHoldBars
   if(InpMaxHoldBars > 0 && !inRollover && CountSymbolPositions() > 0)
      EnforceTimeStop(currentBarTime);

   // 2. Do not open new trades during rollover, off-session, or when already holding a position
   if(inRollover || CountSymbolPositions() > 0)
      return;
   if(BotBridge_IsPaused(InpMagicNumber))
   {
      if(IsWithinSessionWindow())
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period, "PAUSED_BY_DASHBOARD", InpTradeComment);
      return;
   }
   if(InpMaxPortfolioPositions > 0 && CountPortfolioPositions() >= InpMaxPortfolioPositions)
      return;
   if(!IsWithinSessionWindow())
      return;

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpAvoidFridayLateEntry && dt.day_of_week == 5 && dt.hour >= InpFridayCutoffHour)
      return;

   // 3. Cooldown, daily trade cap, consecutive-loss pause, and daily loss circuit breaker
   if(InpCooldownBars > 0 && g_lastEntryBarTime > 0)
   {
      int barsSince = Bars(_Symbol, _Period, g_lastEntryBarTime, currentBarTime) - 1;
      if(barsSince < InpCooldownBars)
         return;
   }

   int tradesToday = 0, consecLosses = 0;
   GetDailySymbolStats(tradesToday, consecLosses);
   if(InpMaxTradesPerDay > 0 && tradesToday >= InpMaxTradesPerDay)
      return;
   if(InpMaxConsecLossesDay > 0 && consecLosses >= InpMaxConsecLossesDay)
   {
      BotBridge_LogRiskGuard(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                             "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay),
                             StringFormat("{\"consec_losses\":%d,\"limit\":%d}", consecLosses, InpMaxConsecLossesDay));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  "CONSEC_LOSS_PAUSE", StringFormat("%d/%d", consecLosses, InpMaxConsecLossesDay));
      return;
   }

   double dailyPnLPct = 0.0;
   if(IsDailyLossLimitHit(dailyPnLPct))
   {
      g_dailyHalted = true;
      BotBridge_LogRiskGuard(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                             "DAILY_LOSS_CAP", StringFormat("%.2f%% <= -%.2f%%", dailyPnLPct, InpMaxDailyLossPct),
                             StringFormat("{\"daily_pnl_pct\":%.2f,\"limit_pct\":%.2f}", dailyPnLPct, InpMaxDailyLossPct));
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  "DAILY_LOSS_CAP", StringFormat("%.2f%%", dailyPnLPct));
      return;
   }
   g_dailyHalted = false;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   // 4. Read dynamic indicator buffers
   int macroCopy = MathMax(InpMacroSlopeBars + 3, 5);
   double mid[], upper[], lower[], rsi[], adx[], atr[], macroMA[];
   ArraySetAsSeries(mid,     true);
   ArraySetAsSeries(upper,   true);
   ArraySetAsSeries(lower,   true);
   ArraySetAsSeries(rsi,     true);
   ArraySetAsSeries(adx,     true);
   ArraySetAsSeries(atr,     true);
   ArraySetAsSeries(macroMA, true);

   if(CopyBuffer(g_hBands,   0, 0, 4, mid)           < 3 ||
      CopyBuffer(g_hBands,   1, 0, 4, upper)         < 3 ||
      CopyBuffer(g_hBands,   2, 0, 4, lower)         < 3 ||
      CopyBuffer(g_hRSI,     0, 0, 4, rsi)           < 3 ||
      CopyBuffer(g_hADX,     0, 0, 5, adx)           < 4 ||
      CopyBuffer(g_hATR,     0, 0, 4, atr)           < 3 ||
      CopyBuffer(g_hMacroMA, 0, 0, macroCopy, macroMA) < macroCopy)
      return;

   if(atr[1] <= 0.0)
      return;
   g_lastATR = atr[1];

   // 5. Regime Filters: Low ADX, non-surging ADX, Bandwidth bounds, Macro Slope, News Candle Guard
   if(InpUseADXRangeFilter)
   {
      if(adx[1] > InpMaxADX)
         return;
      if(InpBlockRisingADX && (adx[1] - adx[3]) > InpMaxADXSurge)
         return;
   }

   double bwATR = (upper[1] - lower[1]) / atr[1];
   if(InpMinBandWidthATR > 0.0 && bwATR < InpMinBandWidthATR)
      return;
   if(InpMaxBandWidthATR > 0.0 && bwATR > InpMaxBandWidthATR)
      return;

   double open1  = iOpen(_Symbol, _Period, 1);
   double high1  = iHigh(_Symbol, _Period, 1);
   double low1   = iLow(_Symbol, _Period, 1);
   double close1 = iClose(_Symbol, _Period, 1);
   double high2  = iHigh(_Symbol, _Period, 2);
   double low2   = iLow(_Symbol, _Period, 2);
   if(open1 <= 0.0 || close1 <= 0.0)
      return;

   double range1 = high1 - low1;
   if(InpMaxSignalCandleATR > 0.0 && range1 > atr[1] * InpMaxSignalCandleATR)
      return;

   if(InpMaxDistFromMacroATR > 0.0 && MathAbs(close1 - macroMA[1]) > atr[1] * InpMaxDistFromMacroATR)
      return;

   // 6. Evaluate Mean-Reversion Buy (+1) / Sell (-1) trigger
   int signal = EvaluateMeanRevSignal(open1, high1, low1, close1, high2, low2, mid, upper, lower, rsi);
   if(signal == 0)
      return;

   string sigDir = (signal > 0) ? "BUY" : "SELL";

   // Block counter-drift fades when 200 EMA is sloping strongly against the fade direction
   if(InpUseMacroSlopeGuard && InpMacroSlopeBars > 0)
   {
      double macroDelta = macroMA[1] - macroMA[1 + InpMacroSlopeBars];
      double maxDrift   = atr[1] * InpMaxMacroSlopeATR;
      if((signal > 0 && macroDelta < -maxDrift) || (signal < 0 && macroDelta > maxDrift))
      {
         BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                     "MACRO_SLOPE_COUNTER_TREND", StringFormat("%s drift=%.2fx ATR", sigDir, macroDelta / atr[1]),
                                     StringFormat("{\"signal\":\"%s\",\"rsi\":%.2f,\"adx\":%.2f,\"macro_drift_atr\":%.2f}",
                                                  sigDir, rsi[1], adx[1], macroDelta / atr[1]));
         return;
      }
   }

   // 7. Compute SL, expected Target Distance, Spread-to-Target Guard, and execute
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0)
      return;

   double entryPrice = (signal > 0) ? ask : bid;

   // Expected distance to the mean target
   double expectedTargetDist = 0.0;
   if(InpTPMode == MR_TP_DYNAMIC_MIDBAND)
      expectedTargetDist = (signal > 0) ? (mid[1] - entryPrice) : (entryPrice - mid[1]);
   else if(InpTPMode == MR_TP_OPPOSITE_BAND)
      expectedTargetDist = (signal > 0) ? (upper[1] - entryPrice) : (entryPrice - lower[1]);
   else
      expectedTargetDist = atr[1] * InpATRMultiplierTP;

   double targetPips = (g_pipSize > 0.0) ? (expectedTargetDist / g_pipSize) : 0.0;
   if(expectedTargetDist < InpMinTargetPips * g_pipSize)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  "TARGET_TOO_SMALL", StringFormat("%s target=%.1fp < %.1fp", sigDir, targetPips, InpMinTargetPips));
      return;
   }

   double spreadPips = GetCurrentSpreadPips();
   if(InpMaxSpreadPips > 0.0 && spreadPips > InpMaxSpreadPips)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  "SPREAD_TOO_WIDE", StringFormat("%s %.2fp > %.2fp", sigDir, spreadPips, InpMaxSpreadPips));
      return;
   }

   if(InpMaxSpreadToTargetPct > 0.0 && targetPips > 0.0 &&
      ((spreadPips / targetPips) * 100.0 > InpMaxSpreadToTargetPct))
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  "SPREAD_TARGET_RATIO", StringFormat("%s %.1f%% > %.1f%%", sigDir, (spreadPips / targetPips) * 100.0, InpMaxSpreadToTargetPct));
      return;
   }

   double slDist = ComputeMeanRevSLDist(signal, entryPrice, low1, low2, high1, high2, atr[1]);
   double lots   = CalculateLotSize(slDist);
   if(lots <= 0.0)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period, "LOT_SIZE_ZERO", sigDir);
      return;
   }

   // Hard server-side TP: exact target in MR_TP_FIXED_ATR (preserving TP > SL even if MinSLPips clamps),
   // or generous safety ceiling in dynamic band modes
   double hardTPDist = 0.0;
   if(InpTPMode == MR_TP_FIXED_ATR)
   {
      hardTPDist = MathMax(atr[1] * InpATRMultiplierTP, GetBrokerMinStopDistance());
      if(InpSLMode == MR_SL_ATR_MULTIPLE && InpATRMultiplierTP > InpATRMultiplierSL && InpATRMultiplierSL > 0.0)
         hardTPDist = MathMax(hardTPDist, slDist * (InpATRMultiplierTP / InpATRMultiplierSL));
   }
   else
   {
      hardTPDist = MathMax(expectedTargetDist * 1.5, atr[1] * MathMax(InpATRMultiplierTP, 2.5));
   }

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string featJson = StringFormat(
      "{\"strategy_family\":\"BollingerRSI_MeanRev\",\"entry_mode\":\"%s\",\"tp_mode\":\"%s\","
      "\"rsi\":%.2f,\"adx\":%.2f,\"bw_atr\":%.2f,\"atr_pips\":%.2f,\"expected_target_pips\":%.2f,"
      "\"mid_band\":%.*f,\"upper_band\":%.*f,\"lower_band\":%.*f}",
      EnumToString(InpEntryMode), EnumToString(InpTPMode), rsi[1], adx[1], bwATR,
      (g_pipSize > 0.0 ? atr[1] / g_pipSize : 0.0), targetPips,
      digits, mid[1], digits, upper[1], digits, lower[1]);

   if(ExecuteMeanRevOrder(signal, lots, entryPrice, slDist, hardTPDist, featJson))
      g_lastEntryBarTime = currentBarTime;
}

//+------------------------------------------------------------------+
//| Evaluate Closed-Bar Bollinger + RSI Reversion Signal             |
//+------------------------------------------------------------------+
int EvaluateMeanRevSignal(const double open1, const double high1, const double low1, const double close1,
                          const double high2, const double low2,
                          const double &mid[], const double &upper[], const double &lower[], const double &rsi[])
{
   if(InpEntryMode == MR_ENTRY_BAND_REENTRY)
   {
      bool buyExcursion  = (low2 <= lower[2]) || (low1 <= lower[1]);
      bool buyOversold   = (rsi[2] <= InpRSIOversold) || (rsi[1] <= InpRSIOversold);
      bool buyReentry    = (close1 > lower[1]) && (close1 > open1) && (close1 < mid[1]);
      if(buyExcursion && buyOversold && buyReentry)
         return(1);

      bool sellExcursion = (high2 >= upper[2]) || (high1 >= upper[1]);
      bool sellOverbgt   = (rsi[2] >= InpRSIOverbought) || (rsi[1] >= InpRSIOverbought);
      bool sellReentry   = (close1 < upper[1]) && (close1 < open1) && (close1 > mid[1]);
      if(sellExcursion && sellOverbgt && sellReentry)
         return(-1);

      return(0);
   }

   // MR_ENTRY_WICK_REJECTION
   double range1 = high1 - low1;
   if(range1 <= 0.0)
      return(0);

   double lowerWick = MathMin(open1, close1) - low1;
   double upperWick = high1 - MathMax(open1, close1);

   if(low1 < lower[1] && rsi[1] <= InpRSIOversold && close1 < mid[1] && (lowerWick / range1) >= InpMinWickRatio)
      return(1);

   if(high1 > upper[1] && rsi[1] >= InpRSIOverbought && close1 > mid[1] && (upperWick / range1) >= InpMinWickRatio)
      return(-1);

   return(0);
}

//+------------------------------------------------------------------+
//| Compute clamped Stop Loss distance                               |
//+------------------------------------------------------------------+
double ComputeMeanRevSLDist(const int signal, const double entryPrice,
                            const double low1, const double low2, const double high1, const double high2,
                            const double atr1)
{
   double rawSL = atr1 * InpATRMultiplierSL;
   if(InpSLMode == MR_SL_SWING_EXTREME)
   {
      double swingBuf = InpSwingBufferPips * g_pipSize;
      if(signal > 0)
         rawSL = entryPrice - (MathMin(low1, low2) - swingBuf);
      else
         rawSL = (MathMax(high1, high2) + swingBuf) - entryPrice;
   }

   double minSL = MathMax(InpMinSLPips * g_pipSize, GetBrokerMinStopDistance());
   double maxSL = InpMaxSLPips * g_pipSize;
   if(rawSL < minSL) rawSL = minSL;
   if(maxSL > minSL && rawSL > maxSL) rawSL = maxSL;
   return(rawSL);
}

//+------------------------------------------------------------------+
//| Close open positions exceeding InpMaxHoldBars                    |
//+------------------------------------------------------------------+
void EnforceTimeStop(const datetime currentBarTime)
{
   if(!IsSymbolTradableAndFresh(_Symbol) || TimeCurrent() < g_closedBackoffUntil)
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      int barsHeld = Bars(_Symbol, _Period, openTime, currentBarTime) - 1;
      if(barsHeld >= InpMaxHoldBars)
      {
         string dirStr = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "BUY" : "SELL";
         double prof = PositionGetDouble(POSITION_PROFIT);
         if(g_trade.PositionClose(ticket))
         {
            PrintFormat("[TIME-STOP] Ticket=%I64u closed after %d bars (max %d).", ticket, barsHeld, InpMaxHoldBars);
            BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                     ticket, dirStr, StringFormat("Time-Stop (%d/%d bars)", barsHeld, InpMaxHoldBars),
                                     StringFormat("{\"ticket\":%I64u,\"bars_held\":%d,\"max_bars\":%d,\"floating_pnl\":%.2f}",
                                                  ticket, barsHeld, InpMaxHoldBars, prof));
         }
         else
         {
            uint rc = g_trade.ResultRetcode();
            if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
            {
               HandleMarketClosedRetcode("CLOSE_TIMESTOP", rc, g_trade.ResultRetcodeDescription());
               return;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Submit market Buy/Sell order                                     |
//+------------------------------------------------------------------+
bool ExecuteMeanRevOrder(const int signal, const double lots, const double entryPrice,
                         const double slDist, const double hardTPDist, const string featuresJson = "{}")
{
   if(!IsSymbolTradableAndFresh(_Symbol) || TimeCurrent() < g_closedBackoffUntil)
      return(false);

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   ENUM_ORDER_TYPE orderType = (signal > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

   double marginReq = 0.0;
   if(!OrderCalcMargin(orderType, _Symbol, lots, entryPrice, marginReq))
      return(false);
   if(marginReq > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.85)
   {
      BotBridge_LogSkipOncePerBar(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  "MARGIN_INSUFFICIENT", StringFormat("need=%.2f free=%.2f", marginReq, AccountInfoDouble(ACCOUNT_MARGIN_FREE)));
      return(false);
   }

   double sl = (signal > 0) ? NormalizeDouble(entryPrice - slDist, digits)
                            : NormalizeDouble(entryPrice + slDist, digits);
   double tp = (signal > 0) ? NormalizeDouble(entryPrice + hardTPDist, digits)
                            : NormalizeDouble(entryPrice - hardTPDist, digits);

   g_trade.SetTypeFillingBySymbol(_Symbol);
   bool ok = (signal > 0)
             ? g_trade.Buy(lots, _Symbol, entryPrice, sl, tp, InpTradeComment)
             : g_trade.Sell(lots, _Symbol, entryPrice, sl, tp, InpTradeComment);

   if(ok)
   {
      ulong tk = (g_trade.ResultOrder() > 0) ? g_trade.ResultOrder() : g_trade.ResultDeal();
      double fillP = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : entryPrice;
      PrintFormat("[MEANREV OK] %s %.2f %s @ %.5f | SL=%.5f | HardTP=%.5f | MidBand=%.5f",
                  (signal > 0 ? "BUY" : "SELL"), lots, _Symbol, fillP, sl, tp, g_liveMidBand);
      BotBridge_LogTradeOpen(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period, tk,
                             (signal > 0 ? "BUY" : "SELL"), lots, entryPrice, fillP, sl, tp,
                             GetCurrentSpreadPips(), g_lastATR, InpTradeComment, featuresJson, g_pipSize);
      return(true);
   }

   uint rc = g_trade.ResultRetcode();
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
   {
      HandleMarketClosedRetcode("ENTRY", rc, g_trade.ResultRetcodeDescription());
      return(false);
   }

   PrintFormat("[MEANREV FAIL] %s %.2f %s | Retcode=%u (%s)",
               (signal > 0 ? "BUY" : "SELL"), lots, _Symbol,
               rc, g_trade.ResultRetcodeDescription());
   BotBridge_LogOrderError(InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                           (signal > 0 ? "BUY" : "SELL"),
                           rc, g_trade.ResultRetcodeDescription(), GetLastError(),
                           entryPrice, lots, sl, tp, InpTradeComment);
   return(false);
}

//+------------------------------------------------------------------+
//| Position sizing & session/accounting helpers                     |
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

bool IsWithinSessionWindow()
{
   if(!InpUseSessionFilter)
      return(true);
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpSessionStartHour <= InpSessionEndHour)
      return(dt.hour >= InpSessionStartHour && dt.hour < InpSessionEndHour);
   return(dt.hour >= InpSessionStartHour || dt.hour < InpSessionEndHour);
}

bool IsInRolloverBlackout()
{
   if(!InpUseRolloverPause)
      return(false);
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(InpRolloverStartHour <= InpRolloverEndHour)
      return(dt.hour >= InpRolloverStartHour && dt.hour < InpRolloverEndHour);
   return(dt.hour >= InpRolloverStartHour || dt.hour < InpRolloverEndHour);
}

bool IsSymbolTradableAndFresh(const string sym)
{
   if(SymbolInfoInteger(sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL)
      return(false);
   datetime lastQuoteTime = (datetime)SymbolInfoInteger(sym, SYMBOL_TIME);
   if(lastQuoteTime > 0 && (TimeCurrent() - lastQuoteTime) > 300)
      return(false);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return(false);
   return(true);
}

void HandleMarketClosedRetcode(const string opName, const uint rc, const string rcDesc)
{
   datetime nowSrv = TimeCurrent();
   g_closedBackoffUntil = nowSrv + 300;
   if((nowSrv - g_lastClosedLogTime) >= 3600)
   {
      g_lastClosedLogTime = nowSrv;
      PrintFormat("[MEANREV SKIP] %s %s paused 5m | rc=%u (%s)", _Symbol, opName, rc, rcDesc);
   }
}

void CloseOwnPositions(const string reason)
{
   if(!IsSymbolTradableAndFresh(_Symbol) || TimeCurrent() < g_closedBackoffUntil)
      return;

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
         PrintFormat("[MEANREV CLOSE] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", InpMagicNumber, "BollingerRSI_MeanRev_EA", _Symbol, _Period,
                                  ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f,\"reason\":\"%s\"}",
                                               ticket, vol, prof, BotBridge_JsonEscape(reason)));
      }
      else
      {
         uint rc = g_trade.ResultRetcode();
         if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_PRICE_OFF || rc == TRADE_RETCODE_NO_CHANGES)
         {
            HandleMarketClosedRetcode("CLOSE_SESSION", rc, g_trade.ResultRetcodeDescription());
            return;
         }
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

void GetDailySymbolStats(int &outTradesToday, int &outConsecLosses)
{
   outTradesToday  = 0;
   outConsecLosses = 0;

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime dayStart = StructToTime(dt);

   if(!HistorySelect(dayStart, TimeCurrent()))
      return;

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;

      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
         outTradesToday++;
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(d, DEAL_PROFIT)
                    + HistoryDealGetDouble(d, DEAL_SWAP)
                    + HistoryDealGetDouble(d, DEAL_COMMISSION);
         if(net < 0.0) outConsecLosses++;
         else if(net > 0.0) outConsecLosses = 0;
      }
   }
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
//| On-chart HUD                                                     |
//+------------------------------------------------------------------+
void UpdateChartHUD()
{
   double rsiBuf[], adxBuf[];
   ArraySetAsSeries(rsiBuf, true);
   ArraySetAsSeries(adxBuf, true);
   if(CopyBuffer(g_hRSI, 0, 0, 2, rsiBuf) < 2 || CopyBuffer(g_hADX, 0, 0, 2, adxBuf) < 2)
      return;

   int tradesToday = 0, consecLosses = 0;
   GetDailySymbolStats(tradesToday, consecLosses);

   double dailyPnLPct = 0.0;
   IsDailyLossLimitHit(dailyPnLPct);

   string stateTag = BotBridge_IsPaused(InpMagicNumber) ? "[PAUSED BY DASHBOARD]"
                     : (g_dailyHalted ? "[HALTED]"
                        : (IsInRolloverBlackout() ? "[ROLLOVER-PAUSE]"
                           : (IsWithinSessionWindow() ? "[ACTIVE]" : "[OFF-SESSION]")));

   string accType = (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL) ? "LIVE" : "DEMO/TEST";
   string hud = StringFormat(
      "%s v1.00 [%s] | %s %s | Target: %s\n"
      "BB(%d, %.1f): Lo=%.5f | Mid=%.5f | Up=%.5f\n"
      "RSI(%d): %.1f | ADX(%d): %.1f (max %.1f) | Spread: %.1f pips\n"
      "Trades Today: %d/%d | Consec Loss: %d/%d | Open: %d | Daily P&L: %.2f%% %s",
      InpTradeComment, accType, _Symbol, EnumToString(_Period), EnumToString(InpTPMode),
      InpBBPeriod, InpBBDeviation, g_liveLowerBand, g_liveMidBand, g_liveUpperBand,
      InpRSIPeriod, rsiBuf[1], InpADXPeriod, adxBuf[1], InpMaxADX, GetCurrentSpreadPips(),
      tradesToday, InpMaxTradesPerDay, consecLosses, InpMaxConsecLossesDay, CountSymbolPositions(),
      dailyPnLPct, stateTag
   );
   Comment(hud);
}
//+------------------------------------------------------------------+
