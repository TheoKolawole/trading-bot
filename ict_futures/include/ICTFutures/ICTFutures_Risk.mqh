//+------------------------------------------------------------------+
//|                                              ICTFutures_Risk.mqh |
//|   Futures / Index CFD Unit System (Handles/Ticks), Dynamic Risk  |
//|   Sizing, Persistent 1R Partial TP/BE/Trail, EOD Flatten & Guards|
//+------------------------------------------------------------------+
#ifndef __ICT_FUTURES_RISK_MQH__
#define __ICT_FUTURES_RISK_MQH__

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>
#include <ICTFutures\ICTFutures_Structure.mqh>

//+------------------------------------------------------------------+
//| Futures-Specific Enums (100% Backward-Compatible IDs)            |
//+------------------------------------------------------------------+
enum ENUM_FUT_UNIT_MODE
{
   FUT_UNIT_HANDLES = 0, // Index Handles / Dollars (1.00 price point: NQ/ES/USTEC/US500/XAU)
   FUT_UNIT_TICKS   = 1  // Exchange Tick Size (SYMBOL_TRADE_TICK_SIZE: 0.25 ES/NQ, 0.01 Oil)
};

enum ENUM_FUT_LOT_MODE
{
   FUT_LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   FUT_LOT_FIXED        = 1  // Fixed Contracts / Lots
};

enum ENUM_FUT_ENTRY_STYLE
{
   FUT_ENTRY_LIMIT_ORDER  = 0, // Pending Limit Order into FVG
   FUT_ENTRY_RETEST_CLOSE = 1  // Market Order on Confirmed Capped Closed-Bar Retest (Recommended)
};

enum ENUM_FUT_FVG_PRICE
{
   FUT_FVG_EDGE    = 0, // FVG Near Edge
   FUT_FVG_CE_50   = 1, // FVG Consequent Encroachment (50%)
   FUT_FVG_EDGE_25 = 2  // 25% Inside FVG
};

enum ENUM_FUT_SL_MODE
{
   FUT_SL_SWEEP_EXTREME = 0, // Beyond Sweep Extreme + ATR Buffer (Recommended)
   FUT_SL_FVG_CANDLE1   = 1, // Beyond FVG Candle [1] + ATR Buffer
   FUT_SL_ATR_MULTIPLE  = 2  // Fixed ATR Multiple
};

enum ENUM_FUT_TP_MODE
{
   FUT_TP_FIXED_RR           = 0, // Fixed R:R Multiple
   FUT_TP_OPPOSING_LIQUIDITY = 1  // Unswept Opposing Liquidity Pool (Fallback to Fixed R:R)
};

enum ENUM_FUT_BIAS_MODE
{
   FUT_BIAS_NONE            = 0, // Neutral (Both Directions on Sweep + MSS)
   FUT_BIAS_HTF_EMA         = 1, // Higher-Timeframe 20/50 EMA Trend Bias
   FUT_BIAS_NY_MIDNIGHT     = 2, // NY 00:00 Midnight Open (Buy Below / Sell Above)
   FUT_BIAS_NY_0830_OPEN    = 3, // NY 08:30 Macro Open (Buy Below / Sell Above)
   FUT_BIAS_NY_0930_OPEN    = 4, // NY 09:30 RTH Equity Open (Buy Below / Sell Above)
   FUT_BIAS_HTF_AND_0830    = 5, // Both HTF EMA Trend & NY 08:30 Open Alignment
   FUT_BIAS_HTF_STRUCTURE   = 6, // Authentic ICT HTF Market Structure & IRL<->ERL Flow
   FUT_BIAS_STRUCT_AND_0830 = 7  // Both ICT HTF Structure & NY 08:30 Open Alignment
};

enum ENUM_FUT_SMT_MODE
{
   FUT_SMT_OFF           = 0, // Disabled (Recommended on low-RAM VPS Strategy Tester)
   FUT_SMT_LIVE_TAG      = 1, // Tag Index SMT on Live/Demo HUD & Bridge (0 Tester Overhead)
   FUT_SMT_STRICT_FILTER = 2  // Require Cross-Index SMT Divergence (USTEC <-> US500)
};

struct SFUT_PositionRiskMemo
{
   ulong  ticket;
   double initialOneR;
};

//+------------------------------------------------------------------+
//| Instrument Unit Size (1.0 Handle or Exchange Tick Size)          |
//+------------------------------------------------------------------+
double FUT_GetUnitSize(const string symbol, const ENUM_FUT_UNIT_MODE mode)
{
   if(mode == FUT_UNIT_TICKS)
   {
      double ts = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      if(ts > 0.0) return(ts);
      return(SymbolInfoDouble(symbol, SYMBOL_POINT));
   }
   return(1.0);
}

double FUT_GetSpreadInUnits(const string symbol, const double unitSize)
{
   if(unitSize <= 0.0) return(0.0);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   return((ask - bid) / unitSize);
}

double FUT_GetMinStopDistance(const string symbol)
{
   double point     = SymbolInfoDouble(symbol, SYMBOL_POINT);
   long   stopLevel = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return((stopLevel + 2) * point);
}

int FUT_GetVolumeDigits(const double step)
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
//| Futures / Index CFD Dynamic Contract/Lot Sizing                  |
//+------------------------------------------------------------------+
double FUT_CalculateLotSize(const string symbol, const ENUM_FUT_LOT_MODE lotMode,
                            const double riskPercent, const double fixedLots,
                            const double maxLotSize, const double slDistPrice)
{
   double volMin  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0)
      return(0.0);

   double rawLots = fixedLots;

   if(lotMode == FUT_LOT_RISK_PERCENT)
   {
      if(slDistPrice <= 0.0) return(0.0);

      double tickSize  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0)
         return(0.0);

      double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney   = equity * (riskPercent / 100.0);
      double moneyPerLot = (slDistPrice / tickSize) * tickValue;
      if(moneyPerLot <= 0.0) return(0.0);

      rawLots = riskMoney / moneyPerLot;
   }

   double cappedMax = MathMin(volMax, maxLotSize);
   double stepped   = MathFloor(rawLots / volStep) * volStep;

   if(stepped < volMin)
   {
      if(lotMode == FUT_LOT_FIXED)
         stepped = volMin;
      else
         return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep) * volStep;

   return(NormalizeDouble(stepped, FUT_GetVolumeDigits(volStep)));
}

//+------------------------------------------------------------------+
//| Position / Order Counts & EOD Flatten                            |
//+------------------------------------------------------------------+
int FUT_CountSymbolPositions(const string symbol, const ulong magic)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      count++;
   }
   return(count);
}

int FUT_CountPortfolioPositions(const ulong magic)
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      count++;
   }
   return(count);
}

int FUT_CountSymbolPendingOrders(const string symbol, const ulong magic)
{
   int count = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != magic) continue;
      count++;
   }
   return(count);
}

void FUT_CancelAllPendingOrders(CTrade &trade, const string symbol, const ulong magic, const string reason)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != magic) continue;
      long oType = OrderGetInteger(ORDER_TYPE);
      string dirStr = (oType == ORDER_TYPE_BUY_LIMIT || oType == ORDER_TYPE_BUY_STOP) ? "BUY" : "SELL";
      if(trade.OrderDelete(ticket))
      {
         PrintFormat("[FUT PENDING CANCEL] Ticket=%I64u (%s).", ticket, reason);
         BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                  symbol, _Period, ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"order_type\":\"%s\",\"reason\":\"%s\"}",
                                               ticket, EnumToString((ENUM_ORDER_TYPE)oType), BotBridge_JsonEscape(reason)));
      }
      else
      {
         BotBridge_LogOrderError(magic, BotBridge_StrategyNameByMagic(magic), symbol, _Period, dirStr,
                                 trade.ResultRetcode(), trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, 0.0, 0.0, 0.0, "FUT_PENDING_CANCEL: " + reason);
      }
   }
}

void FUT_FlattenSymbolEOD(CTrade &trade, const string symbol, const ulong magic, const string reason)
{
   FUT_CancelAllPendingOrders(trade, symbol, magic, reason);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      string dirStr = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "BUY" : "SELL";
      double vol = PositionGetDouble(POSITION_VOLUME);
      double prof = PositionGetDouble(POSITION_PROFIT);
      if(trade.PositionClose(ticket))
      {
         PrintFormat("[FUT EOD FLATTEN] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("EOD_FLATTEN", magic, BotBridge_StrategyNameByMagic(magic),
                                  symbol, _Period, ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f,\"reason\":\"%s\"}",
                                               ticket, vol, prof, BotBridge_JsonEscape(reason)));
      }
      else
      {
         BotBridge_LogOrderError(magic, BotBridge_StrategyNameByMagic(magic), symbol, _Period, dirStr,
                                 trade.ResultRetcode(), trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, vol, 0.0, 0.0, "FUT_EOD_FLATTEN: " + reason);
      }
   }
}

//+------------------------------------------------------------------+
//| Pending Order Pre-Fill Runaway / SL / Expiry Invalidation        |
//+------------------------------------------------------------------+
void FUT_ManagePendingInvalidation(CTrade &trade, const string symbol, const ulong magic,
                                   const double invalidateAtRR, const datetime maxOrderTime)
{
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return;

   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != magic) continue;

      long   oType  = OrderGetInteger(ORDER_TYPE);
      double oPrice = OrderGetDouble(ORDER_PRICE_OPEN);
      double oSL    = OrderGetDouble(ORDER_SL);
      double oTP    = OrderGetDouble(ORDER_TP);

      if(maxOrderTime > 0 && TimeCurrent() >= maxOrderTime)
      {
         if(trade.OrderDelete(ticket))
         {
            PrintFormat("[FUT PENDING EXPIRED] Ticket=%I64u.", ticket);
            BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                     symbol, _Period, ticket, (oType == ORDER_TYPE_BUY_LIMIT ? "BUY" : "SELL"),
                                     "PENDING_EXPIRED",
                                     StringFormat("{\"ticket\":%I64u,\"code\":\"PENDING_EXPIRED\",\"open_price\":%.2f}", ticket, oPrice));
         }
         continue;
      }

      double slDist = MathAbs(oPrice - oSL);
      if(slDist <= 0.0) continue;

      if(oType == ORDER_TYPE_BUY_LIMIT)
      {
         double runAway = (invalidateAtRR > 0.0) ? (oPrice + slDist * invalidateAtRR)
                                                 : ((oTP > oPrice) ? oTP : 0.0);
         if((runAway > 0.0 && bid >= runAway) || (oSL > 0.0 && bid <= oSL))
         {
            string code = (oSL > 0.0 && bid <= oSL) ? "PENDING_SL_BREACHED" : "PENDING_RUNAWAY_TARGET";
            if(trade.OrderDelete(ticket))
            {
               PrintFormat("[FUT PENDING INVALIDATED] BUY_LIMIT %I64u canceled pre-fill (%s).", ticket, code);
               BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "BUY", code,
                                        StringFormat("{\"ticket\":%I64u,\"code\":\"%s\",\"bid\":%.2f,\"sl\":%.2f,\"runaway\":%.2f}",
                                                     ticket, code, bid, oSL, runAway));
            }
         }
      }
      else if(oType == ORDER_TYPE_SELL_LIMIT)
      {
         double runAway = (invalidateAtRR > 0.0) ? (oPrice - slDist * invalidateAtRR)
                                                 : ((oTP > 0.0 && oTP < oPrice) ? oTP : 0.0);
         if((runAway > 0.0 && ask <= runAway) || (oSL > 0.0 && ask >= oSL))
         {
            string code = (oSL > 0.0 && ask >= oSL) ? "PENDING_SL_BREACHED" : "PENDING_RUNAWAY_TARGET";
            if(trade.OrderDelete(ticket))
            {
               PrintFormat("[FUT PENDING INVALIDATED] SELL_LIMIT %I64u canceled pre-fill (%s).", ticket, code);
               BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "SELL", code,
                                        StringFormat("{\"ticket\":%I64u,\"code\":\"%s\",\"ask\":%.2f,\"sl\":%.2f,\"runaway\":%.2f}",
                                                     ticket, code, ask, oSL, runAway));
            }
         }
      }
   }
}

bool FUT_CheckFreeMargin(const ENUM_ORDER_TYPE orderType, const string symbol,
                         const double lots, const double entryPrice, const double maxUseFraction)
{
   double marginRequired = 0.0;
   if(!OrderCalcMargin(orderType, symbol, lots, entryPrice, marginRequired))
      return(false);
   return(marginRequired <= AccountInfoDouble(ACCOUNT_MARGIN_FREE) * maxUseFraction);
}

//+------------------------------------------------------------------+
//| Restart-Safe Daily Loss / Daily Profit Target / Streak Guards    |
//+------------------------------------------------------------------+
datetime FUT_GetServerDayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   return(StructToTime(dt));
}

bool FUT_IsDailyGuardTriggered(const double maxDailyLossPct, const double dailyProfitLockPct,
                               double &outDailyPnLPct, string &outReason)
{
   outDailyPnLPct = 0.0;
   outReason      = "";
   if(maxDailyLossPct <= 0.0 && dailyProfitLockPct <= 0.0)
      return(false);

   datetime dayStart = FUT_GetServerDayStart();
   double realizedToday = 0.0;

   if(HistorySelect(dayStart, TimeCurrent()))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0) continue;
         long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
         {
            realizedToday += HistoryDealGetDouble(t, DEAL_PROFIT)
                           + HistoryDealGetDouble(t, DEAL_SWAP)
                           + HistoryDealGetDouble(t, DEAL_COMMISSION);
         }
      }
   }

   double balance     = AccountInfoDouble(ACCOUNT_BALANCE);
   double floatingPnL = AccountInfoDouble(ACCOUNT_PROFIT);
   double dayStartBal = balance - realizedToday;
   if(dayStartBal <= 0.0)
      return(false);

   outDailyPnLPct = ((realizedToday + floatingPnL) / dayStartBal) * 100.0;

   if(maxDailyLossPct > 0.0 && outDailyPnLPct <= -maxDailyLossPct)
   {
      outReason = "DAILY_LOSS_LIMIT";
      return(true);
   }
   if(dailyProfitLockPct > 0.0 && outDailyPnLPct >= dailyProfitLockPct)
   {
      outReason = "DAILY_PROFIT_LOCK";
      return(true);
   }
   return(false);
}

void FUT_GetDailySymbolStats(const string symbol, const ulong magic,
                             int &outTradesToday, int &outConsecLosses)
{
   outTradesToday  = 0;
   outConsecLosses = 0;

   datetime dayStart = FUT_GetServerDayStart();
   if(!HistorySelect(dayStart, TimeCurrent()))
      return;

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != symbol) continue;
      if((ulong)HistoryDealGetInteger(t, DEAL_MAGIC) != magic) continue;

      long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
      {
         outTradesToday++;
      }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(t, DEAL_PROFIT)
                    + HistoryDealGetDouble(t, DEAL_SWAP)
                    + HistoryDealGetDouble(t, DEAL_COMMISSION);
         if(net < 0.0)      outConsecLosses++;
         else if(net > 0.0) outConsecLosses = 0;
      }
   }
}

//+------------------------------------------------------------------+
//| Open Position Management (Persistent Initial-1R Memo +           |
//| Partial TP, Break-Even & ATR Trailing)                           |
//+------------------------------------------------------------------+
bool FUT_WasPartialDone(const ulong &doneTickets[], const ulong ticket)
{
   int n = ArraySize(doneTickets);
   for(int i = 0; i < n; i++)
      if(doneTickets[i] == ticket) return(true);
   return(false);
}

void FUT_MarkPartialDone(ulong &doneTickets[], const ulong ticket)
{
   int n = ArraySize(doneTickets);
   if(n > 64)
   {
      for(int i = 0; i < n - 1; i++) doneTickets[i] = doneTickets[i + 1];
      doneTickets[n - 1] = ticket;
      return;
   }
   ArrayResize(doneTickets, n + 1);
   doneTickets[n] = ticket;
}

double FUT_ResolveInitialOneR(const ulong ticket, const long posType,
                              const double openPrice, const double currentSL,
                              const double currentTP, const double atrVal)
{
   static SFUT_PositionRiskMemo s_memos[];
   int n = ArraySize(s_memos);

   for(int i = 0; i < n; i++)
   {
      if(s_memos[i].ticket == ticket && s_memos[i].initialOneR > 0.0)
         return(s_memos[i].initialOneR);
   }

   double oneR = 0.0;
   if(posType == POSITION_TYPE_BUY && currentSL > 0.0 && currentSL < openPrice)
      oneR = openPrice - currentSL;
   else if(posType == POSITION_TYPE_SELL && currentSL > openPrice)
      oneR = currentSL - openPrice;
   else if(currentTP > 0.0 && MathAbs(currentTP - openPrice) > 0.0)
      oneR = MathAbs(currentTP - openPrice) / 2.2;
   else if(atrVal > 0.0)
      oneR = atrVal * 1.5;

   if(oneR > 0.0)
   {
      if(n >= 64)
      {
         for(int i = 0; i < n - 1; i++) s_memos[i] = s_memos[i + 1];
         s_memos[n - 1].ticket      = ticket;
         s_memos[n - 1].initialOneR = oneR;
      }
      else
      {
         ArrayResize(s_memos, n + 1);
         s_memos[n].ticket      = ticket;
         s_memos[n].initialOneR = oneR;
      }
   }
   return(oneR);
}

void FUT_ManageOpenPositions(CTrade &trade, const string symbol, const ulong magic,
                             const bool usePartialTP, const double partialTriggerR, const double partialClosePct,
                             const bool useBreakEven, const double beTriggerR, const double beLockR,
                             const bool useATRTrail, const double atrVal,
                             const double trailStartR, const double trailDistATR, const double trailStepATR,
                             ulong &partialDoneTickets[])
{
   if(!usePartialTP && !useBreakEven && !useATRTrail) return;

   int total = PositionsTotal();
   if(total == 0) return;

   int    digits  = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point   = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double ask     = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(symbol, SYMBOL_BID);
   double minStop = FUT_GetMinStopDistance(symbol);
   double freeze  = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL) * point;
   double volMin  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double volStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   int    volDig  = FUT_GetVolumeDigits(volStep);

   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;

      long   posType   = PositionGetInteger(POSITION_TYPE);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL = PositionGetDouble(POSITION_SL);
      double currentTP = PositionGetDouble(POSITION_TP);
      double volume    = PositionGetDouble(POSITION_VOLUME);

      double oneR = FUT_ResolveInitialOneR(ticket, posType, openPrice, currentSL, currentTP, atrVal);
      if(oneR <= 0.0) continue;

      double profitDist = (posType == POSITION_TYPE_BUY) ? (bid - openPrice) : (openPrice - ask);
      double profitR    = profitDist / oneR;

      if(usePartialTP && partialTriggerR > 0.0 && partialClosePct > 0.0 && partialClosePct < 100.0 &&
         profitR >= partialTriggerR && !FUT_WasPartialDone(partialDoneTickets, ticket))
      {
         double closeVol = NormalizeDouble(MathFloor((volume * (partialClosePct / 100.0)) / volStep) * volStep, volDig);
         double remVol   = NormalizeDouble(volume - closeVol, volDig);
         if(closeVol >= volMin && remVol >= volMin)
         {
            if(trade.PositionClosePartial(ticket, closeVol))
            {
               FUT_MarkPartialDone(partialDoneTickets, ticket);
               PrintFormat("[FUT PARTIAL TP] Ticket=%I64u closed %.2f at %.2fR.", ticket, closeVol, profitR);
               BotBridge_LogTradeManage("TRADE_PARTIAL_TP", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, (posType == POSITION_TYPE_BUY ? "BUY" : "SELL"),
                                        StringFormat("Closed %.2f/%.2f lots at +%.2fR", closeVol, volume, profitR),
                                        StringFormat("{\"ticket\":%I64u,\"closed_vol\":%.2f,\"rem_vol\":%.2f,\"profit_r\":%.2f,\"trigger_r\":%.2f}",
                                                     ticket, closeVol, remVol, profitR, partialTriggerR));
            }
            else
            {
               BotBridge_LogOrderError(magic, BotBridge_StrategyNameByMagic(magic), symbol, _Period,
                                       (posType == POSITION_TYPE_BUY ? "BUY" : "SELL"),
                                       trade.ResultRetcode(), trade.ResultRetcodeDescription(), GetLastError(),
                                       0.0, closeVol, currentSL, currentTP, "FUT_PARTIAL_TP");
            }
         }
         else
         {
            FUT_MarkPartialDone(partialDoneTickets, ticket);
         }
      }

      double newSL = currentSL;
      bool   isTrailMove = false;
      bool   isBEMove    = false;
      if(posType == POSITION_TYPE_BUY)
      {
         if(useBreakEven && profitR >= beTriggerR)
         {
            double beSL = NormalizeDouble(openPrice + oneR * beLockR, digits);
            if(beSL > newSL && (bid - beSL) >= minStop) { newSL = beSL; isBEMove = true; }
         }
         if(useATRTrail && atrVal > 0.0 && profitR >= trailStartR)
         {
            double trailSL = NormalizeDouble(bid - atrVal * trailDistATR, digits);
            if(trailSL > openPrice && (trailSL - newSL) >= (atrVal * trailStepATR) && (bid - trailSL) >= minStop)
            {
               newSL = trailSL;
               isTrailMove = true;
            }
         }
         if(newSL > currentSL + point && (currentSL == 0.0 || MathAbs(bid - currentSL) > freeze))
         {
            if(trade.PositionModify(ticket, newSL, currentTP))
            {
               string evType = isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED");
               BotBridge_LogTradeManage(evType, magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "BUY",
                                        StringFormat("SL %.*f -> %.*f (+%.2fR)", digits, currentSL, digits, newSL, profitR),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"profit_r\":%.2f,\"atr\":%.*f}",
                                                     ticket, digits, currentSL, digits, newSL, profitR, digits, atrVal));
            }
         }
      }
      else if(posType == POSITION_TYPE_SELL)
      {
         if(useBreakEven && profitR >= beTriggerR)
         {
            double beSL = NormalizeDouble(openPrice - oneR * beLockR, digits);
            if((newSL == 0.0 || beSL < newSL) && (beSL - ask) >= minStop) { newSL = beSL; isBEMove = true; }
         }
         if(useATRTrail && atrVal > 0.0 && profitR >= trailStartR)
         {
            double trailSL = NormalizeDouble(ask + atrVal * trailDistATR, digits);
            if(trailSL < openPrice && (newSL == 0.0 || (newSL - trailSL) >= (atrVal * trailStepATR)) && (trailSL - ask) >= minStop)
            {
               newSL = trailSL;
               isTrailMove = true;
            }
         }
         if(newSL > 0.0 && (currentSL == 0.0 || newSL < currentSL - point) &&
            (currentSL == 0.0 || MathAbs(currentSL - ask) > freeze))
         {
            if(trade.PositionModify(ticket, newSL, currentTP))
            {
               string evType = isTrailMove ? "TRADE_TRAIL_MOVED" : (isBEMove ? "TRADE_BE_MOVED" : "TRADE_SL_MOVED");
               BotBridge_LogTradeManage(evType, magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "SELL",
                                        StringFormat("SL %.*f -> %.*f (+%.2fR)", digits, currentSL, digits, newSL, profitR),
                                        StringFormat("{\"ticket\":%I64u,\"old_sl\":%.*f,\"new_sl\":%.*f,\"profit_r\":%.2f,\"atr\":%.*f}",
                                                     ticket, digits, currentSL, digits, newSL, profitR, digits, atrVal));
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Optional Chart Drawings (Auto-disabled during optimization)      |
//+------------------------------------------------------------------+
void FUT_DrawSetupVisuals(const string prefix, const SFUT_Setup &setup,
                          const datetime extendToTime, const bool enabled)
{
   if(!enabled || MQLInfoInteger(MQL_OPTIMIZATION)) return;
   string id = prefix + "_" + IntegerToString((long)setup.setupTime);

   if(setup.fvg.valid)
   {
      string fvgName = id + "_FVG";
      color  fvgClr  = (setup.direction > 0) ? clrMediumSeaGreen : clrIndianRed;
      if(ObjectFind(0, fvgName) < 0)
      {
         ObjectCreate(0, fvgName, OBJ_RECTANGLE, 0, setup.fvg.thirdBarTime, setup.fvg.zoneHigh, extendToTime, setup.fvg.zoneLow);
         ObjectSetInteger(0, fvgName, OBJPROP_COLOR, fvgClr);
         ObjectSetInteger(0, fvgName, OBJPROP_BACK, true);
         ObjectSetInteger(0, fvgName, OBJPROP_FILL, true);
         ObjectSetInteger(0, fvgName, OBJPROP_SELECTABLE, false);
      }
   }
   if(setup.mssLevel > 0.0)
   {
      string mssName = id + "_MSS";
      if(ObjectFind(0, mssName) < 0)
      {
         ObjectCreate(0, mssName, OBJ_TREND, 0, setup.fvg.thirdBarTime, setup.mssLevel, extendToTime, setup.mssLevel);
         ObjectSetInteger(0, mssName, OBJPROP_COLOR, (setup.direction > 0 ? clrDodgerBlue : clrOrangeRed));
         ObjectSetInteger(0, mssName, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, mssName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, mssName, OBJPROP_SELECTABLE, false);
      }
   }
   if(setup.sweepLevel > 0.0)
   {
      string swName = id + "_SWEEP";
      if(ObjectFind(0, swName) < 0)
      {
         ObjectCreate(0, swName, OBJ_TREND, 0, setup.fvg.thirdBarTime, setup.sweepLevel, extendToTime, setup.sweepLevel);
         ObjectSetInteger(0, swName, OBJPROP_COLOR, clrMagenta);
         ObjectSetInteger(0, swName, OBJPROP_STYLE, STYLE_DASHDOT);
         ObjectSetInteger(0, swName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, swName, OBJPROP_SELECTABLE, false);
      }
   }
}

#endif // __ICT_FUTURES_RISK_MQH__
