//+------------------------------------------------------------------+
//|                                                ICTForex_Risk.mqh |
//|   Institutional Risk, Order Sizing, Persistent Initial-1R        |
//|   Partial TP / Break-Even / Trailing, Pending Lifecycle & Guards |
//+------------------------------------------------------------------+
#ifndef __ICT_RISK_MQH__
#define __ICT_RISK_MQH__

#include <Trade\Trade.mqh>
#include <BotBridge\BotBridge.mqh>

//+------------------------------------------------------------------+
//| Shared Risk & Execution Enums (100% Backward-Compatible IDs)     |
//+------------------------------------------------------------------+
enum ENUM_ICT_LOT_MODE
{
   ICT_LOT_RISK_PERCENT = 0, // Dynamic (% Equity Risk per Trade)
   ICT_LOT_FIXED        = 1  // Fixed Lot Size
};

enum ENUM_ICT_ENTRY_STYLE
{
   ICT_ENTRY_LIMIT_ORDER  = 0, // Pending Limit Order into FVG (Classic ICT)
   ICT_ENTRY_RETEST_CLOSE = 1  // Market Order on Confirmed Capped Closed-Bar Retest
};

enum ENUM_ICT_FVG_PRICE
{
   ICT_FVG_EDGE          = 0, // FVG Near Edge (Highest Fill Rate)
   ICT_FVG_CE_50         = 1, // FVG Consequent Encroachment (50% Midpoint)
   ICT_FVG_EDGE_25       = 2  // 25% Inside FVG (Balanced Fill Rate & R:R)
};

enum ENUM_ICT_TP_MODE
{
   ICT_TP_FIXED_RR           = 0, // Fixed Risk-to-Reward Multiple
   ICT_TP_OPPOSING_LIQUIDITY = 1  // Unswept Opposing Liquidity Pool (Fallback to Fixed R:R)
};

enum ENUM_ICT_SL_MODE
{
   ICT_SL_SWEEP_EXTREME = 0, // Beyond Liquidity Sweep Extreme + Buffer
   ICT_SL_FVG_CANDLE1   = 1, // Beyond FVG Candle [1] Extreme + Buffer
   ICT_SL_ATR_MULTIPLE  = 2  // Fixed ATR Multiple
};

enum ENUM_ICT_BIAS_MODE
{
   ICT_BIAS_NONE                = 0, // Neutral (Trade Both Directions on Sweep + MSS)
   ICT_BIAS_HTF_EMA             = 1, // Higher-Timeframe 20/50 EMA Trend Bias
   ICT_BIAS_MIDNIGHT_OPEN       = 2, // NY Midnight Open (Buy Below / Sell Above)
   ICT_BIAS_HTF_AND_MIDNIGHT    = 3, // Both HTF EMA Trend & NY Midnight Open
   ICT_BIAS_HTF_STRUCTURE       = 4, // Authentic ICT HTF Market Structure & IRL<->ERL Flow
   ICT_BIAS_STRUCT_AND_MIDNIGHT = 5  // Both ICT HTF Structure & NY Midnight Open
};

enum ENUM_ICT_SMT_MODE
{
   ICT_SMT_OFF           = 0, // Disabled
   ICT_SMT_LIVE_TAG      = 1, // Tag SMT Confluence on Live/Demo HUD & Bridge (0 Tester Overhead)
   ICT_SMT_STRICT_FILTER = 2  // Require Cross-Pair SMT Divergence (EURUSD<->GBPUSD)
};

struct SICT_PositionRiskMemo
{
   ulong  ticket;
   double initialOneR;
};

//+------------------------------------------------------------------+
//| Pip Size & Broker Minimum Distances                              |
//+------------------------------------------------------------------+
double ICT_GetPipSize(const string symbol)
{
   int digits   = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   return((digits == 3 || digits == 5) ? (point * 10.0) : point);
}

double ICT_GetCurrentSpreadPips(const string symbol, const double pipSize)
{
   if(pipSize <= 0.0) return(0.0);
   double ask = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(symbol, SYMBOL_BID);
   return((ask - bid) / pipSize);
}

double ICT_GetMinStopDistance(const string symbol)
{
   double point     = SymbolInfoDouble(symbol, SYMBOL_POINT);
   long   stopLevel = SymbolInfoInteger(symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return((stopLevel + 2) * point);
}

int ICT_GetVolumeDigits(const double step)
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
//| Dynamic % Equity Position Sizing (Floored to Volume Step)        |
//+------------------------------------------------------------------+
double ICT_CalculateLotSize(const string symbol, const ENUM_ICT_LOT_MODE lotMode,
                            const double riskPercent, const double fixedLots,
                            const double maxLotSize, const double slDistPrice)
{
   double volMin  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double volMax  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double volStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   if(volStep <= 0.0 || volMin <= 0.0)
      return(0.0);

   double rawLots = fixedLots;

   if(lotMode == ICT_LOT_RISK_PERCENT)
   {
      if(slDistPrice <= 0.0)
         return(0.0);

      double tickSize  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0)
         return(0.0);

      double equity      = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney   = equity * (riskPercent / 100.0);
      double moneyPerLot = (slDistPrice / tickSize) * tickValue;
      if(moneyPerLot <= 0.0)
         return(0.0);

      rawLots = riskMoney / moneyPerLot;
   }

   double cappedMax = MathMin(volMax, maxLotSize);
   double stepped   = MathFloor(rawLots / volStep) * volStep;

   if(stepped < volMin)
   {
      if(lotMode == ICT_LOT_FIXED)
         stepped = volMin;
      else
         return(0.0);
   }
   if(stepped > cappedMax)
      stepped = MathFloor(cappedMax / volStep) * volStep;

   return(NormalizeDouble(stepped, ICT_GetVolumeDigits(volStep)));
}

//+------------------------------------------------------------------+
//| Position & Pending Order Counting Helpers                        |
//+------------------------------------------------------------------+
int ICT_CountSymbolPositions(const string symbol, const ulong magic)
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

int ICT_CountPortfolioPositions(const ulong magic)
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

int ICT_CountSymbolPendingOrders(const string symbol, const ulong magic)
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

void ICT_CancelAllPendingOrders(CTrade &trade, const string symbol, const ulong magic, const string reason)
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
         PrintFormat("[PENDING CANCEL] Ticket=%I64u deleted (%s).", ticket, reason);
         BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                  symbol, _Period, ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"order_type\":\"%s\",\"reason\":\"%s\"}",
                                               ticket, EnumToString((ENUM_ORDER_TYPE)oType), BotBridge_JsonEscape(reason)));
      }
      else
      {
         PrintFormat("[PENDING CANCEL ERR] Ticket=%I64u Retcode=%u (%s)",
                     ticket, trade.ResultRetcode(), trade.ResultRetcodeDescription());
         BotBridge_LogOrderError(magic, BotBridge_StrategyNameByMagic(magic), symbol, _Period, dirStr,
                                 trade.ResultRetcode(), trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, 0.0, 0.0, 0.0, "PENDING_CANCEL: " + reason);
      }
   }
}

void ICT_CloseAllSymbolPositions(CTrade &trade, const string symbol, const ulong magic, const string reason)
{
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
         PrintFormat("[POS CLOSE] Ticket=%I64u closed (%s).", ticket, reason);
         BotBridge_LogTradeManage("TRADE_SIGNAL_EXIT", magic, BotBridge_StrategyNameByMagic(magic),
                                  symbol, _Period, ticket, dirStr, reason,
                                  StringFormat("{\"ticket\":%I64u,\"volume\":%.2f,\"floating_pnl\":%.2f,\"reason\":\"%s\"}",
                                               ticket, vol, prof, BotBridge_JsonEscape(reason)));
      }
      else
      {
         BotBridge_LogOrderError(magic, BotBridge_StrategyNameByMagic(magic), symbol, _Period, dirStr,
                                 trade.ResultRetcode(), trade.ResultRetcodeDescription(), GetLastError(),
                                 0.0, vol, 0.0, 0.0, "POS_CLOSE: " + reason);
      }
   }
}

//+------------------------------------------------------------------+
//| Cancel Pending Limit Orders if Target Hit Pre-Fill or Expired    |
//+------------------------------------------------------------------+
void ICT_ManagePendingOrderInvalidation(CTrade &trade, const string symbol, const ulong magic,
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
            PrintFormat("[PENDING EXPIRED] Ticket=%I64u canceled at expiry.", ticket);
            BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                     symbol, _Period, ticket, (oType == ORDER_TYPE_BUY_LIMIT ? "BUY" : "SELL"),
                                     "PENDING_EXPIRED",
                                     StringFormat("{\"ticket\":%I64u,\"code\":\"PENDING_EXPIRED\",\"open_price\":%.5f}", ticket, oPrice));
         }
         continue;
      }

      double slDist = MathAbs(oPrice - oSL);
      if(slDist <= 0.0) continue;

      if(oType == ORDER_TYPE_BUY_LIMIT)
      {
         double runAwayLevel = 0.0;
         if(invalidateAtRR > 0.0)
            runAwayLevel = oPrice + slDist * invalidateAtRR;
         else if(oTP > oPrice)
            runAwayLevel = oTP;

         if(runAwayLevel > 0.0 && bid >= runAwayLevel)
         {
            if(trade.OrderDelete(ticket))
            {
               PrintFormat("[PENDING INVALIDATED] BUY_LIMIT %I64u: price reached %.5f before fill.", ticket, runAwayLevel);
               BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "BUY", "PENDING_RUNAWAY_TARGET",
                                        StringFormat("{\"ticket\":%I64u,\"code\":\"PENDING_RUNAWAY_TARGET\",\"level\":%.5f,\"bid\":%.5f}",
                                                     ticket, runAwayLevel, bid));
            }
         }
         else if(oSL > 0.0 && bid <= oSL)
         {
            if(trade.OrderDelete(ticket))
            {
               PrintFormat("[PENDING INVALIDATED] BUY_LIMIT %I64u: price breached SL %.5f before fill.", ticket, oSL);
               BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "BUY", "PENDING_SL_BREACHED",
                                        StringFormat("{\"ticket\":%I64u,\"code\":\"PENDING_SL_BREACHED\",\"sl\":%.5f,\"bid\":%.5f}",
                                                     ticket, oSL, bid));
            }
         }
      }
      else if(oType == ORDER_TYPE_SELL_LIMIT)
      {
         double runAwayLevel = 0.0;
         if(invalidateAtRR > 0.0)
            runAwayLevel = oPrice - slDist * invalidateAtRR;
         else if(oTP > 0.0 && oTP < oPrice)
            runAwayLevel = oTP;

         if(runAwayLevel > 0.0 && ask <= runAwayLevel)
         {
            if(trade.OrderDelete(ticket))
            {
               PrintFormat("[PENDING INVALIDATED] SELL_LIMIT %I64u: price reached %.5f before fill.", ticket, runAwayLevel);
               BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "SELL", "PENDING_RUNAWAY_TARGET",
                                        StringFormat("{\"ticket\":%I64u,\"code\":\"PENDING_RUNAWAY_TARGET\",\"level\":%.5f,\"ask\":%.5f}",
                                                     ticket, runAwayLevel, ask));
            }
         }
         else if(oSL > 0.0 && ask >= oSL)
         {
            if(trade.OrderDelete(ticket))
            {
               PrintFormat("[PENDING INVALIDATED] SELL_LIMIT %I64u: price breached SL %.5f before fill.", ticket, oSL);
               BotBridge_LogTradeManage("PENDING_CANCELED", magic, BotBridge_StrategyNameByMagic(magic),
                                        symbol, _Period, ticket, "SELL", "PENDING_SL_BREACHED",
                                        StringFormat("{\"ticket\":%I64u,\"code\":\"PENDING_SL_BREACHED\",\"sl\":%.5f,\"ask\":%.5f}",
                                                     ticket, oSL, ask));
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Margin Safety Check                                              |
//+------------------------------------------------------------------+
bool ICT_CheckFreeMargin(const ENUM_ORDER_TYPE orderType, const string symbol,
                         const double lots, const double entryPrice, const double maxUseFraction)
{
   double marginRequired = 0.0;
   if(!OrderCalcMargin(orderType, symbol, lots, entryPrice, marginRequired))
      return(false);

   double freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   return(marginRequired <= freeMargin * maxUseFraction);
}

//+------------------------------------------------------------------+
//| Restart-Safe Daily Account Loss & Symbol Trade/Loss Statistics   |
//+------------------------------------------------------------------+
datetime ICT_GetServerDayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return(StructToTime(dt));
}

bool ICT_IsDailyLossLimitHit(const double maxDailyLossPct, double &outDailyPnLPct)
{
   outDailyPnLPct = 0.0;
   if(maxDailyLossPct <= 0.0)
      return(false);

   datetime dayStart = ICT_GetServerDayStart();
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
   return(outDailyPnLPct <= -maxDailyLossPct);
}

void ICT_GetDailySymbolStats(const string symbol, const ulong magic,
                             int &outTradesToday, int &outConsecLosses)
{
   outTradesToday  = 0;
   outConsecLosses = 0;

   datetime dayStart = ICT_GetServerDayStart();
   if(!HistorySelect(dayStart, TimeCurrent()))
      return;

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket == 0) continue;
      if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != symbol) continue;
      if((ulong)HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != magic) continue;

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
//| Open Position Management: Persistent Initial-1R Memo +           |
//| Partial TP (once per ticket) + Break-Even + ATR Trailing Stop    |
//+------------------------------------------------------------------+
bool ICT_WasPartialDone(const ulong &doneTickets[], const ulong ticket)
{
   int n = ArraySize(doneTickets);
   for(int i = 0; i < n; i++)
      if(doneTickets[i] == ticket) return(true);
   return(false);
}

void ICT_MarkPartialDone(ulong &doneTickets[], const ulong ticket)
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

double ICT_ResolveInitialOneR(const ulong ticket, const long posType,
                              const double openPrice, const double currentSL,
                              const double currentTP, const double atrVal)
{
   static SICT_PositionRiskMemo s_memos[];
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
      oneR = MathAbs(currentTP - openPrice) / 2.2; // Restart fallback after BE move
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

void ICT_ManageOpenPositions(CTrade &trade, const string symbol, const ulong magic,
                             const bool usePartialTP, const double partialTriggerR, const double partialClosePct,
                             const bool useBreakEven, const double beTriggerR, const double beLockR,
                             const bool useATRTrail, const double atrVal,
                             const double trailStartR, const double trailDistATR, const double trailStepATR,
                             ulong &partialDoneTickets[])
{
   if(!usePartialTP && !useBreakEven && !useATRTrail)
      return;

   int total = PositionsTotal();
   if(total == 0) return;

   int    digits  = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double point   = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double ask     = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double bid     = SymbolInfoDouble(symbol, SYMBOL_BID);
   double minStop = ICT_GetMinStopDistance(symbol);
   double freeze  = SymbolInfoInteger(symbol, SYMBOL_TRADE_FREEZE_LEVEL) * point;
   double volMin  = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double volStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   int    volDig  = ICT_GetVolumeDigits(volStep);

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

      double oneR = ICT_ResolveInitialOneR(ticket, posType, openPrice, currentSL, currentTP, atrVal);
      if(oneR <= 0.0) continue;

      double profitDist = (posType == POSITION_TYPE_BUY) ? (bid - openPrice) : (openPrice - ask);
      double profitR    = profitDist / oneR;

      // 1. Optional Partial Take Profit (at most once per ticket)
      if(usePartialTP && partialTriggerR > 0.0 && partialClosePct > 0.0 && partialClosePct < 100.0 &&
         profitR >= partialTriggerR && !ICT_WasPartialDone(partialDoneTickets, ticket))
      {
         double rawClose = volume * (partialClosePct / 100.0);
         double closeVol = NormalizeDouble(MathFloor(rawClose / volStep) * volStep, volDig);
         double remVol   = NormalizeDouble(volume - closeVol, volDig);

         if(closeVol >= volMin && remVol >= volMin)
         {
            if(trade.PositionClosePartial(ticket, closeVol))
            {
               ICT_MarkPartialDone(partialDoneTickets, ticket);
               PrintFormat("[PARTIAL TP] Ticket=%I64u closed %.2f lots at %.2fR (remaining %.2f).",
                           ticket, closeVol, profitR, remVol);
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
                                       0.0, closeVol, currentSL, currentTP, "PARTIAL_TP");
            }
         }
         else
         {
            ICT_MarkPartialDone(partialDoneTickets, ticket);
         }
      }

      // 2. Break-Even & ATR Trailing Stop
      double newSL = currentSL;
      bool   isTrailMove = false;
      bool   isBEMove    = false;

      if(posType == POSITION_TYPE_BUY)
      {
         if(useBreakEven && profitR >= beTriggerR)
         {
            double beSL = NormalizeDouble(openPrice + oneR * beLockR, digits);
            if(beSL > newSL && (bid - beSL) >= minStop)
            {
               newSL = beSL;
               isBEMove = true;
            }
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
            if((newSL == 0.0 || beSL < newSL) && (beSL - ask) >= minStop)
            {
               newSL = beSL;
               isBEMove = true;
            }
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

#endif // __ICT_RISK_MQH__
