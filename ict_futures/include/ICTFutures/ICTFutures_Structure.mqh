//+------------------------------------------------------------------+
//|                                         ICTFutures_Structure.mqh |
//|   Non-Repainting ICT Futures & Index/Gold CFD Engine v1.20:      |
//|   17:00-NY PDH/PDL, Same-Day ONH/ONL, 09:30 OR, NYAM & Lunch,    |
//|   MTF Swings & EQH/EQL, Reclaim Sweep, V/W MSS, OB+FVG & SMT     |
//+------------------------------------------------------------------+
#ifndef __ICT_FUTURES_STRUCTURE_MQH__
#define __ICT_FUTURES_STRUCTURE_MQH__

#include <ICTFutures\ICTFutures_Time.mqh>

struct SFUT_SwingPoint
{
   int      barIndex;
   datetime barTime;
   double   price;
   bool     isHigh;
};

struct SFUT_LiquidityPool
{
   double   price;
   bool     isBuySide;
   bool     isMajor;
   bool     isSwept;
   datetime refTime;
   string   label;
};

struct SFUT_SweepEvent
{
   bool     valid;
   int      direction;     // +1 SSL swept (Buy setup), -1 BSL swept (Sell setup)
   int      sweepBarIndex;
   datetime sweepBarTime;
   double   sweptLevel;
   double   sweepExtreme;
   string   poolLabel;
};

struct SFUT_FVG
{
   bool     valid;
   int      direction;     // +1 Bullish FVG, -1 Bearish FVG
   int      thirdBarIndex; // Bar index c >= 1 of 3-candle FVG [c+2, c+1, c]
   datetime thirdBarTime;
   double   zoneHigh;
   double   zoneLow;
   double   cePrice;
   double   candle1Low;
   double   candle1High;
   double   dispBodyATR;
   bool     hasOBConfluence;
};

struct SFUT_Setup
{
   bool     valid;
   int      direction;
   datetime setupTime;
   double   mssLevel;
   double   sweepLevel;
   double   sweepExtreme;
   string   sweepLabel;
   double   rangeLow;
   double   rangeHigh;
   SFUT_FVG fvg;
   bool     hasSMT;
};

//+------------------------------------------------------------------+
//| Fast Zero-Handle Closed-Bar True Range Average                   |
//+------------------------------------------------------------------+
double FUT_CalcSimpleATR(const string symbol, const ENUM_TIMEFRAMES tf,
                         const int period = 14, const int startBar = 1)
{
   int avail = Bars(symbol, tf);
   if(avail <= startBar + period + 1 || period <= 0)
      return(0.0);

   double sum = 0.0;
   int    cnt = 0;
   for(int i = startBar; i < startBar + period; i++)
   {
      double h  = iHigh(symbol, tf, i);
      double l  = iLow(symbol,  tf, i);
      double pc = iClose(symbol, tf, i + 1);
      if(h <= 0.0 || l <= 0.0 || pc <= 0.0) continue;
      double tr = MathMax(h - l, MathMax(MathAbs(h - pc), MathAbs(l - pc)));
      sum += tr;
      cnt++;
   }
   return((cnt > 0) ? (sum / (double)cnt) : 0.0);
}

//+------------------------------------------------------------------+
//| Non-Repainting Fractal Swing Detection (barIdx >= swingRight + 1)|
//+------------------------------------------------------------------+
bool FUT_IsConfirmedSwingHigh(const string symbol, const ENUM_TIMEFRAMES tf,
                              const int barIdx, const int swingLeft, const int swingRight)
{
   if(barIdx < swingRight + 1) return(false);
   double h = iHigh(symbol, tf, barIdx);
   if(h <= 0.0) return(false);

   for(int l = 1; l <= swingLeft; l++)
      if(iHigh(symbol, tf, barIdx + l) > h) return(false);
   for(int r = 1; r <= swingRight; r++)
      if(iHigh(symbol, tf, barIdx - r) >= h) return(false);
   return(true);
}

bool FUT_IsConfirmedSwingLow(const string symbol, const ENUM_TIMEFRAMES tf,
                             const int barIdx, const int swingLeft, const int swingRight)
{
   if(barIdx < swingRight + 1) return(false);
   double l = iLow(symbol, tf, barIdx);
   if(l <= 0.0) return(false);

   for(int lf = 1; lf <= swingLeft; lf++)
      if(iLow(symbol, tf, barIdx + lf) < l) return(false);
   for(int r = 1; r <= swingRight; r++)
      if(iLow(symbol, tf, barIdx - r) <= l) return(false);
   return(true);
}

bool FUT_IsPoolAlreadySwept(const string symbol, const ENUM_TIMEFRAMES ltf,
                            const double price, const bool isBuySide,
                            const datetime refTime, const double tolPrice)
{
   int maxScan = MathMin(Bars(symbol, ltf) - 2, 2400);
   for(int b = 1; b <= maxScan; b++)
   {
      datetime bt = iTime(symbol, ltf, b);
      if(bt == 0 || bt <= refTime)
         break;

      if(isBuySide && iHigh(symbol, ltf, b) >= price + tolPrice)
         return(true);
      if(!isBuySide && iLow(symbol, ltf, b) <= price - tolPrice)
         return(true);
   }
   return(false);
}

void FUT_AddPool(const string symbol, const ENUM_TIMEFRAMES ltf,
                 SFUT_LiquidityPool &pools[], const double price,
                 const bool isBuySide, const bool isMajor,
                 const datetime refTime, const string label, const double sweepTol)
{
   if(price <= 0.0 || refTime <= 0) return;
   int n = ArraySize(pools);
   ArrayResize(pools, n + 1);
   pools[n].price     = price;
   pools[n].isBuySide = isBuySide;
   pools[n].isMajor   = isMajor;
   pools[n].refTime   = refTime;
   pools[n].label     = label;
   pools[n].isSwept   = FUT_IsPoolAlreadySwept(symbol, ltf, price, isBuySide, refTime, sweepTol);
}

//+------------------------------------------------------------------+
//| Collect Futures & Equity-Index Priority Liquidity Pools          |
//| Priority: 17:00-NY PDH/PDL -> PWH/PWL -> MTF EQH/EQL ->          |
//|   Same-Day ONH/ONL -> 09:30 ORH/ORL -> London -> NYAM & Lunch -> |
//|   Confirmed MTF Structural Swings                                |
//+------------------------------------------------------------------+
int FUT_CollectLiquidityPools(const string symbol, const ENUM_TIMEFRAMES ltf,
                              const datetime currentBrokerTime, const SFUT_TimeConfig &tcfg,
                              const bool usePDHL, const bool usePWHL,
                              const bool useOvernightHL, const bool useOpeningRangeHL,
                              const bool useLondonHL, const bool useNYAMAndLunchHL,
                              const bool useSwings, const int swingLookbackBars,
                              const int swingLeft, const int swingRight,
                              SFUT_LiquidityPool &pools[],
                              const ENUM_TIMEFRAMES structureTF = PERIOD_CURRENT,
                              const bool useEQHL = true,
                              const double eqhlTolATR = 0.20)
{
   ArrayResize(pools, 0);

   ENUM_TIMEFRAMES sTF = (structureTF == PERIOD_CURRENT || PeriodSeconds(structureTF) < PeriodSeconds(ltf))
                         ? ltf : structureTF;
   double point    = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double sweepTol = MathMax(point * 2.0, FUT_CalcSimpleATR(symbol, ltf, 14, 1) * 0.03);

   // 1. True 17:00-NY Previous Trading Day High / Low (PDH / PDL)
   if(usePDHL)
   {
      double pdh = 0.0, pdl = 0.0;
      datetime pdEnd = 0;
      if(FUT_GetPreviousNYTradingDayHL(symbol, currentBrokerTime, tcfg, pdh, pdl, pdEnd))
      {
         FUT_AddPool(symbol, ltf, pools, pdh, true,  true, pdEnd, "PDH", sweepTol);
         FUT_AddPool(symbol, ltf, pools, pdl, false, true, pdEnd, "PDL", sweepTol);
      }
   }

   // 2. Previous Completed Week High / Low (finalized at current W1[0] open)
   if(usePWHL && Bars(symbol, PERIOD_W1) >= 3)
   {
      datetime w1FinalTime = iTime(symbol, PERIOD_W1, 0);
      if(w1FinalTime == 0) w1FinalTime = iTime(symbol, PERIOD_W1, 1) + 5 * 86400;
      FUT_AddPool(symbol, ltf, pools, iHigh(symbol, PERIOD_W1, 1), true,  true, w1FinalTime, "PWH", sweepTol);
      FUT_AddPool(symbol, ltf, pools, iLow(symbol,  PERIOD_W1, 1), false, true, w1FinalTime, "PWL", sweepTol);
   }

   // Pre-scan confirmed swings on sTF for EQH/EQL + Swing pools
   SFUT_SwingPoint sHighs[], sLows[];
   ArrayResize(sHighs, 0);
   ArrayResize(sLows, 0);

   if(useSwings || useEQHL)
   {
      int minAgeSec = MathMax(PeriodSeconds(ltf) * 3, PeriodSeconds(sTF) * (swingRight + 1));
      int maxBar    = MathMin(Bars(symbol, sTF) - swingLeft - 2, swingLookbackBars);
      int startBar  = swingRight + 1;

      for(int i = startBar; i <= maxBar && (ArraySize(sHighs) < 10 || ArraySize(sLows) < 10); i++)
      {
         datetime bt = iTime(symbol, sTF, i);
         if(bt == 0) break;
         datetime confirmedAt = bt + (datetime)(swingRight * PeriodSeconds(sTF));
         if((currentBrokerTime - bt) < minAgeSec)
            continue;

         if(ArraySize(sHighs) < 10 && FUT_IsConfirmedSwingHigh(symbol, sTF, i, swingLeft, swingRight))
         {
            int nh = ArraySize(sHighs);
            ArrayResize(sHighs, nh + 1);
            sHighs[nh].barIndex = i;
            sHighs[nh].barTime  = confirmedAt;
            sHighs[nh].price    = iHigh(symbol, sTF, i);
            sHighs[nh].isHigh   = true;
         }
         if(ArraySize(sLows) < 10 && FUT_IsConfirmedSwingLow(symbol, sTF, i, swingLeft, swingRight))
         {
            int nl = ArraySize(sLows);
            ArrayResize(sLows, nl + 1);
            sLows[nl].barIndex = i;
            sLows[nl].barTime  = confirmedAt;
            sLows[nl].price    = iLow(symbol, sTF, i);
            sLows[nl].isHigh   = false;
         }
      }
   }

   // 3. Relative Equal Highs / Equal Lows (EQH / EQL)
   if(useEQHL)
   {
      double sATR = FUT_CalcSimpleATR(symbol, sTF, 14, 1);
      double tol  = (sATR > 0.0) ? (sATR * MathMax(0.05, eqhlTolATR)) : (point * 50.0);

      int eqhAdded = 0;
      for(int a = 0; a < ArraySize(sHighs) && eqhAdded < 2; a++)
      {
         for(int b = a + 1; b < ArraySize(sHighs); b++)
         {
            if(MathAbs(sHighs[a].price - sHighs[b].price) <= tol)
            {
               double eqPrice = MathMax(sHighs[a].price, sHighs[b].price);
               bool cleanBetween = true;
               for(int m = sHighs[a].barIndex + 1; m < sHighs[b].barIndex; m++)
               {
                  if(iHigh(symbol, sTF, m) > eqPrice + tol * 0.5) { cleanBetween = false; break; }
               }
               if(cleanBetween)
               {
                  FUT_AddPool(symbol, ltf, pools, eqPrice, true, false, sHighs[a].barTime, "EQH", sweepTol);
                  eqhAdded++;
                  break;
               }
            }
         }
      }

      int eqlAdded = 0;
      for(int a = 0; a < ArraySize(sLows) && eqlAdded < 2; a++)
      {
         for(int b = a + 1; b < ArraySize(sLows); b++)
         {
            if(MathAbs(sLows[a].price - sLows[b].price) <= tol)
            {
               double eqPrice = MathMin(sLows[a].price, sLows[b].price);
               bool cleanBetween = true;
               for(int m = sLows[a].barIndex + 1; m < sLows[b].barIndex; m++)
               {
                  if(iLow(symbol, sTF, m) < eqPrice - tol * 0.5) { cleanBetween = false; break; }
               }
               if(cleanBetween)
               {
                  FUT_AddPool(symbol, ltf, pools, eqPrice, false, false, sLows[a].barTime, "EQL", sweepTol);
                  eqlAdded++;
                  break;
               }
            }
         }
      }
   }

   // 4. Same-Day Overnight Globex / Pre-Market High & Low (18:00 NY -> 09:30 NY)
   if(useOvernightHL)
   {
      double onH = 0.0, onL = 0.0;
      datetime onEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 18 * 60, 9 * 60 + 30, onH, onL, onEnd, true))
      {
         FUT_AddPool(symbol, ltf, pools, onH, true,  true, onEnd, "ONH", sweepTol);
         FUT_AddPool(symbol, ltf, pools, onL, false, true, onEnd, "ONL", sweepTol);
      }
   }

   // 5. Same-Day 09:30 Opening Range / Judas Swing High & Low (09:30 NY -> 10:00 NY; active >= 10:00 NY today!)
   if(useOpeningRangeHL)
   {
      double orH = 0.0, orL = 0.0;
      datetime orEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 9 * 60 + 30, 10 * 60, orH, orL, orEnd, true))
      {
         FUT_AddPool(symbol, ltf, pools, orH, true,  true, orEnd, "ORH_0930", sweepTol);
         FUT_AddPool(symbol, ltf, pools, orL, false, true, orEnd, "ORL_0930", sweepTol);
      }
   }

   // 6. Same-Day London Session High / Low (02:00 NY -> 05:00 NY; active >= 05:00 NY today!)
   if(useLondonHL)
   {
      double lonH = 0.0, lonL = 0.0;
      datetime lonEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 2 * 60, 5 * 60, lonH, lonL, lonEnd, true))
      {
         FUT_AddPool(symbol, ltf, pools, lonH, true,  true, lonEnd, "LONDON_H", sweepTol);
         FUT_AddPool(symbol, ltf, pools, lonL, false, true, lonEnd, "LONDON_L", sweepTol);
      }
   }

   // 7. Same-Day NY AM (09:30-12:00 NY) & NY Lunch (12:00-13:30 NY) High/Low strictly for PM Session raids!
   if(useNYAMAndLunchHL)
   {
      double amH = 0.0, amL = 0.0;
      datetime amEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 9 * 60 + 30, 12 * 60, amH, amL, amEnd, true))
      {
         FUT_AddPool(symbol, ltf, pools, amH, true,  true, amEnd, "NYAM_H", sweepTol);
         FUT_AddPool(symbol, ltf, pools, amL, false, true, amEnd, "NYAM_L", sweepTol);
      }

      double luH = 0.0, luL = 0.0;
      datetime luEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 12 * 60, 13 * 60 + 30, luH, luL, luEnd, true))
      {
         FUT_AddPool(symbol, ltf, pools, luH, true,  true, luEnd, "LUNCH_H", sweepTol);
         FUT_AddPool(symbol, ltf, pools, luL, false, true, luEnd, "LUNCH_L", sweepTol);
      }
   }

   // 8. Confirmed MTF/LTF Structural Swings
   if(useSwings)
   {
      int hLim = MathMin(ArraySize(sHighs), 6);
      int lLim = MathMin(ArraySize(sLows),  6);
      for(int i = 0; i < hLim; i++)
         FUT_AddPool(symbol, ltf, pools, sHighs[i].price, true,  false, sHighs[i].barTime, "SWING_H", sweepTol);
      for(int i = 0; i < lLim; i++)
         FUT_AddPool(symbol, ltf, pools, sLows[i].price,  false, false, sLows[i].barTime,  "SWING_L", sweepTol);
   }

   return(ArraySize(pools));
}

//+------------------------------------------------------------------+
//| Detect Fresh Priority Liquidity Sweep within lookbackBars        |
//+------------------------------------------------------------------+
bool FUT_DetectLiquiditySweep(const string symbol, const ENUM_TIMEFRAMES tf,
                              const SFUT_LiquidityPool &pools[],
                              const int lookbackBars, const double minSweepDist,
                              const bool requireReclaimClose, const int directionFilter,
                              SFUT_SweepEvent &outSweep, const int minSweepBar = 1)
{
   ZeroMemory(outSweep);
   outSweep.valid = false;

   int poolCount = ArraySize(pools);
   if(poolCount == 0) return(false);

   int totalBars = Bars(symbol, tf);
   int maxScan   = MathMin(lookbackBars, totalBars - 5);
   int startBar  = MathMax(1, minSweepBar);
   if(maxScan < startBar) return(false);

   double ltfATR        = FUT_CalcSimpleATR(symbol, tf, 14, 1);
   double strictBreak   = (ltfATR > 0.0) ? (ltfATR * 2.0) : DBL_MAX;
   double runawayBreak  = (ltfATR > 0.0) ? (ltfATR * 3.5) : DBL_MAX;
   double latestClose   = iClose(symbol, tf, 1);

   for(int b = startBar; b <= maxScan; b++)
   {
      datetime bTime = iTime(symbol, tf, b);
      if(bTime == 0) break;

      double bHigh  = iHigh(symbol, tf, b);
      double bLow   = iLow(symbol,  tf, b);
      double bClose = iClose(symbol, tf, b);

      for(int p = 0; p < poolCount; p++)
      {
         if(!pools[p].isBuySide && directionFilter < 0) continue;
         if(pools[p].isBuySide  && directionFilter > 0) continue;
         if(pools[p].refTime >= bTime) continue;

         double lvl = pools[p].price;

         if(!pools[p].isBuySide)
         {
            if(bLow <= lvl - minSweepDist)
            {
               bool fresh = true;
               int maxFresh = MathMin(totalBars - 2, b + 2400);
               for(int k = b + 1; k <= maxFresh; k++)
               {
                  if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                  if(iLow(symbol, tf, k) <= lvl - minSweepDist)
                  {
                     fresh = false;
                     break;
                  }
               }
               if(!fresh)
                  continue;

               int    closesBelow  = 0;
               bool   anyReclaim   = (bClose > lvl) || (latestClose > lvl);
               bool   strictCrash  = false;
               bool   runawayCrash = false;
               double extreme      = bLow;

               for(int e = MathMax(1, b - 2); e <= MathMin(maxScan, b + 1); e++)
               {
                  double eLow   = iLow(symbol,  tf, e);
                  double eClose = iClose(symbol, tf, e);
                  if(eLow < extreme) extreme = eLow;
                  if(eClose < lvl) closesBelow++;
                  else             anyReclaim = true;
                  if((lvl - eClose) > strictBreak)  strictCrash  = true;
                  if((lvl - eClose) > runawayBreak) runawayCrash = true;
               }

               if(requireReclaimClose)
               {
                  if(strictCrash || closesBelow > 3 || !anyReclaim || latestClose < lvl - (ltfATR * 0.15))
                     continue;
               }
               else
               {
                  if(runawayCrash && ltfATR > 0.0 && (lvl - latestClose) > (ltfATR * 2.0))
                     continue;
               }

               outSweep.valid         = true;
               outSweep.direction     = 1;
               outSweep.sweepBarIndex = b;
               outSweep.sweepBarTime  = bTime;
               outSweep.sweptLevel    = lvl;
               outSweep.sweepExtreme  = extreme;
               outSweep.poolLabel     = pools[p].label;
               return(true);
            }
         }
         else
         {
            if(bHigh >= lvl + minSweepDist)
            {
               bool fresh = true;
               int maxFresh = MathMin(totalBars - 2, b + 2400);
               for(int k = b + 1; k <= maxFresh; k++)
               {
                  if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                  if(iHigh(symbol, tf, k) >= lvl + minSweepDist)
                  {
                     fresh = false;
                     break;
                  }
               }
               if(!fresh)
                  continue;

               int    closesAbove  = 0;
               bool   anyReclaim   = (bClose < lvl) || (latestClose < lvl);
               bool   strictCrash  = false;
               bool   runawayCrash = false;
               double extreme      = bHigh;

               for(int e = MathMax(1, b - 2); e <= MathMin(maxScan, b + 1); e++)
               {
                  double eHigh  = iHigh(symbol,  tf, e);
                  double eClose = iClose(symbol, tf, e);
                  if(eHigh > extreme) extreme = eHigh;
                  if(eClose > lvl) closesAbove++;
                  else             anyReclaim = true;
                  if((eClose - lvl) > strictBreak)  strictCrash  = true;
                  if((eClose - lvl) > runawayBreak) runawayCrash = true;
               }

               if(requireReclaimClose)
               {
                  if(strictCrash || closesAbove > 3 || !anyReclaim || latestClose > lvl + (ltfATR * 0.15))
                     continue;
               }
               else
               {
                  if(runawayCrash && ltfATR > 0.0 && (latestClose - lvl) > (ltfATR * 2.0))
                     continue;
               }

               outSweep.valid         = true;
               outSweep.direction     = -1;
               outSweep.sweepBarIndex = b;
               outSweep.sweepBarTime  = bTime;
               outSweep.sweptLevel    = lvl;
               outSweep.sweepExtreme  = extreme;
               outSweep.poolLabel     = pools[p].label;
               return(true);
            }
         }
      }
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Detect Displaced Unmitigated Fair Value Gap + Order Block Flag   |
//+------------------------------------------------------------------+
bool FUT_DetectFVGAtBar(const string symbol, const ENUM_TIMEFRAMES tf,
                        const int c, const int direction,
                        const double atrVal, const double unitSize,
                        const double minGapATR, const double minGapUnits,
                        const double minDispBodyATR, const double minBodyRatio,
                        SFUT_FVG &outFVG)
{
   ZeroMemory(outFVG);
   outFVG.valid = false;

   if(c < 1 || atrVal <= 0.0 || Bars(symbol, tf) <= c + 4)
      return(false);

   double o1 = iOpen(symbol,  tf, c + 2);
   double h1 = iHigh(symbol,  tf, c + 2);
   double l1 = iLow(symbol,   tf, c + 2);
   double c1 = iClose(symbol, tf, c + 2);
   double o2 = iOpen(symbol,  tf, c + 1);
   double h2 = iHigh(symbol,  tf, c + 1);
   double l2 = iLow(symbol,   tf, c + 1);
   double c2 = iClose(symbol, tf, c + 1);
   double h3 = iHigh(symbol,  tf, c);
   double l3 = iLow(symbol,   tf, c);

   double range2 = h2 - l2;
   double body2  = MathAbs(c2 - o2);
   if(range2 <= 0.0) return(false);

   double bodyRatio = body2 / range2;
   double bodyATR   = body2 / atrVal;
   if(bodyATR < minDispBodyATR || bodyRatio < minBodyRatio)
      return(false);

   double minGap = MathMax(atrVal * minGapATR, unitSize * minGapUnits);

   if(direction > 0)
   {
      if(c2 <= o2) return(false);
      if((l3 - h1) < minGap) return(false);

      for(int k = c - 1; k >= 1; k--)
         if(iClose(symbol, tf, k) < h1) return(false);

      bool obConf = (c1 < o1) || (iClose(symbol, tf, c + 3) < iOpen(symbol, tf, c + 3) &&
                                  iHigh(symbol, tf, c + 3) >= l2);

      outFVG.valid           = true;
      outFVG.direction       = 1;
      outFVG.thirdBarIndex   = c;
      outFVG.thirdBarTime    = iTime(symbol, tf, c);
      outFVG.zoneHigh        = l3;
      outFVG.zoneLow         = h1;
      outFVG.cePrice         = (l3 + h1) * 0.5;
      outFVG.candle1Low      = l1;
      outFVG.candle1High     = h1;
      outFVG.dispBodyATR     = bodyATR;
      outFVG.hasOBConfluence = obConf;
      return(true);
   }
   else if(direction < 0)
   {
      if(c2 >= o2) return(false);
      if((l1 - h3) < minGap) return(false);

      for(int k = c - 1; k >= 1; k--)
         if(iClose(symbol, tf, k) > l1) return(false);

      bool obConf = (c1 > o1) || (iClose(symbol, tf, c + 3) > iOpen(symbol, tf, c + 3) &&
                                  iLow(symbol, tf, c + 3) <= h2);

      outFVG.valid           = true;
      outFVG.direction       = -1;
      outFVG.thirdBarIndex   = c;
      outFVG.thirdBarTime    = iTime(symbol, tf, c);
      outFVG.zoneHigh        = l1;
      outFVG.zoneLow         = h3;
      outFVG.cePrice         = (l1 + h3) * 0.5;
      outFVG.candle1Low      = l1;
      outFVG.candle1High     = h1;
      outFVG.dispBodyATR     = bodyATR;
      outFVG.hasOBConfluence = obConf;
      return(true);
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Pre-Impulse Opposing Swing Point (Fixes V-Reversal MSS Bug #4)   |
//+------------------------------------------------------------------+
bool FUT_IsPreImpulseOpposingSwing(const string symbol, const ENUM_TIMEFRAMES tf,
                                   const int barIdx, const int impulseBar,
                                   const int swingLeft, const int swingRight,
                                   const bool isHigh)
{
   if(barIdx < impulseBar + 2)
      return(false);

   int rightEnd = MathMax(impulseBar + 1, barIdx - swingRight);

   if(isHigh)
   {
      double h = iHigh(symbol, tf, barIdx);
      if(h <= 0.0) return(false);
      for(int l = 1; l <= swingLeft; l++)
         if(iHigh(symbol, tf, barIdx + l) > h) return(false);
      for(int r = barIdx - 1; r >= rightEnd; r--)
         if(iHigh(symbol, tf, r) >= h) return(false);
      return(true);
   }
   else
   {
      double lo = iLow(symbol, tf, barIdx);
      if(lo <= 0.0) return(false);
      for(int l = 1; l <= swingLeft; l++)
         if(iLow(symbol, tf, barIdx + l) < lo) return(false);
      for(int r = barIdx - 1; r >= rightEnd; r--)
         if(iLow(symbol, tf, r) <= lo) return(false);
      return(true);
   }
}

//+------------------------------------------------------------------+
//| Market Structure Shift (MSS): Sweep-Anchored Closed Swing Break  |
//+------------------------------------------------------------------+
bool FUT_ConfirmMSS(const string symbol, const ENUM_TIMEFRAMES tf,
                    const int direction, const int fvgThirdBar,
                    const int maxSwingsLookback, const int swingLeft, const int swingRight,
                    double &outMSSLevel, const int sweepBarIndex = 0)
{
   outMSSLevel = 0.0;

   int impulseBar  = fvgThirdBar + 1;
   int searchStart = MathMax(impulseBar + 1, swingRight + 1);
   int searchEnd   = MathMin(Bars(symbol, tf) - swingLeft - 2, fvgThirdBar + maxSwingsLookback);
   if(searchEnd < searchStart)
      return(false);

   double brokenLevel = 0.0;
   int    swingBar    = -1;

   // Confirmed fractal swing MSS or pre-impulse V-reversal opposing swing
   for(int i = searchStart; i <= searchEnd; i++)
   {
      if(direction > 0 && (FUT_IsConfirmedSwingHigh(symbol, tf, i, swingLeft, swingRight) ||
                           FUT_IsPreImpulseOpposingSwing(symbol, tf, i, impulseBar, swingLeft, swingRight, true)))
      {
         brokenLevel = iHigh(symbol, tf, i);
         swingBar    = i;
         break;
      }
      if(direction < 0 && (FUT_IsConfirmedSwingLow(symbol, tf, i, swingLeft, swingRight) ||
                           FUT_IsPreImpulseOpposingSwing(symbol, tf, i, impulseBar, swingLeft, swingRight, false)))
      {
         brokenLevel = iLow(symbol, tf, i);
         swingBar    = i;
         break;
      }
   }

   if(swingBar < 0 || brokenLevel <= 0.0)
      return(false);

   bool brokeWithClose = false;
   for(int b = impulseBar; b >= 1; b--)
   {
      double cl = iClose(symbol, tf, b);
      if(direction > 0 && cl > brokenLevel) { brokeWithClose = true; break; }
      if(direction < 0 && cl < brokenLevel) { brokeWithClose = true; break; }
   }
   if(!brokeWithClose)
      return(false);

   for(int prev = swingBar - 1; prev >= impulseBar + 2; prev--)
   {
      double cl = iClose(symbol, tf, prev);
      if(direction > 0 && cl > brokenLevel) return(false);
      if(direction < 0 && cl < brokenLevel) return(false);
   }

   outMSSLevel = brokenLevel;
   return(true);
}

//+------------------------------------------------------------------+
//| Authentic ICT Higher-Timeframe Market Structure & IRL<->ERL Bias |
//+------------------------------------------------------------------+
int FUT_EvaluateHTFStructureBias(const string symbol, const ENUM_TIMEFRAMES htf)
{
   int avail = Bars(symbol, htf);
   if(avail < 40) return(99);

   double sh1 = 0.0, sh2 = 0.0;
   int    sh1Bar = -1;
   double sl1 = 0.0, sl2 = 0.0;
   int    sl1Bar = -1;

   int maxScan = MathMin(avail - 4, 60);
   for(int i = 2; i <= maxScan && (sh2 <= 0.0 || sl2 <= 0.0); i++)
   {
      if(sh2 <= 0.0 && FUT_IsConfirmedSwingHigh(symbol, htf, i, 2, 1))
      {
         if(sh1 <= 0.0) { sh1 = iHigh(symbol, htf, i); sh1Bar = i; }
         else           { sh2 = iHigh(symbol, htf, i); }
      }
      if(sl2 <= 0.0 && FUT_IsConfirmedSwingLow(symbol, htf, i, 2, 1))
      {
         if(sl1 <= 0.0) { sl1 = iLow(symbol, htf, i); sl1Bar = i; }
         else           { sl2 = iLow(symbol, htf, i); }
      }
   }

   if(sh1 <= 0.0 || sl1 <= 0.0)
      return(99);

   double c1 = iClose(symbol, htf, 1);
   double o1 = iOpen(symbol,  htf, 1);
   double l1 = iLow(symbol,   htf, 1);
   double h1 = iHigh(symbol,  htf, 1);
   double l2 = iLow(symbol,   htf, 2);
   double h2 = iHigh(symbol,  htf, 2);

   if(c1 > sh1) return(1);
   if(c1 < sl1) return(-1);

   if((l1 < sl1 || l2 < sl1) && c1 > sl1 && c1 > o1) return(1);
   if((h1 > sh1 || h2 > sh1) && c1 < sh1 && c1 < o1) return(-1);

   if(sh2 > 0.0 && sl2 > 0.0)
   {
      if(sh1 > sh2 && sl1 >= sl2) return(1);
      if(sl1 < sl2 && sh1 <= sh2) return(-1);
   }

   if(sl1Bar > 0 && sh1Bar > 0)
   {
      if(sl1Bar < sh1Bar && c1 >= (sh1 + sl1) * 0.5) return(1);
      if(sh1Bar < sl1Bar && c1 <= (sh1 + sl1) * 0.5) return(-1);
   }

   double mid = (sh1 + sl1) * 0.5;
   return((c1 > mid) ? 1 : ((c1 < mid) ? -1 : 99));
}

//+------------------------------------------------------------------+
//| Auto-Detect Correlated US Index SMT Sibling (USTECm <-> US500m)  |
//+------------------------------------------------------------------+
string FUT_ResolveSMTSymbol(const string chartSymbol, const string customSMTSymbol)
{
   string custom = customSMTSymbol;
   StringTrimLeft(custom);
   StringTrimRight(custom);
   if(StringLen(custom) > 0)
   {
      if(SymbolInfoInteger(custom, SYMBOL_EXIST))
         return(custom);
      return("");
   }

   string up = chartSymbol;
   StringToUpper(up);
   string cand = "";

   int pUSTEC = StringFind(up, "USTEC");
   int pUS500 = StringFind(up, "US500");
   int pUS30  = StringFind(up, "US30");
   int pNAS   = StringFind(up, "NAS100");
   int pMNQ   = StringFind(up, "MNQ");
   int pMES   = StringFind(up, "MES");

   if(pUSTEC >= 0)
      cand = StringSubstr(chartSymbol, 0, pUSTEC) + "US500" + StringSubstr(chartSymbol, pUSTEC + 5);
   else if(pUS500 >= 0)
      cand = StringSubstr(chartSymbol, 0, pUS500) + "USTEC" + StringSubstr(chartSymbol, pUS500 + 5);
   else if(pUS30 >= 0)
      cand = StringSubstr(chartSymbol, 0, pUS30) + "US500" + StringSubstr(chartSymbol, pUS30 + 4);
   else if(pNAS >= 0)
      cand = StringSubstr(chartSymbol, 0, pNAS) + "US500" + StringSubstr(chartSymbol, pNAS + 6);
   else if(pMNQ == 0)
      cand = "MES" + StringSubstr(chartSymbol, 3);
   else if(pMES == 0)
      cand = "MNQ" + StringSubstr(chartSymbol, 3);
   else if(StringFind(up, "NQ") == 0)
      cand = "ES" + StringSubstr(chartSymbol, 2);
   else if(StringFind(up, "ES") == 0)
      cand = "NQ" + StringSubstr(chartSymbol, 2);

   if(StringLen(cand) > 0 && SymbolInfoInteger(cand, SYMBOL_EXIST))
      return(cand);

   return("");
}

//+------------------------------------------------------------------+
//| Check Cross-Index SMT Divergence at Sweep Timestamp              |
//+------------------------------------------------------------------+
bool FUT_CheckSMTDivergence(const string primarySym, const string smtSym,
                            const ENUM_TIMEFRAMES tf, const int direction,
                            const SFUT_SweepEvent &sweep)
{
   if(StringLen(smtSym) == 0 || !sweep.valid || sweep.sweepBarIndex < 1)
      return(false);
   if(Bars(smtSym, tf) < 50)
      return(false);

   datetime sweepTime = sweep.sweepBarTime;
   int maxRefScan     = MathMin(Bars(primarySym, tf) - 3, sweep.sweepBarIndex + 96);
   int refBarPrimary  = -1;
   double bestDiff    = DBL_MAX;

   for(int i = sweep.sweepBarIndex + 2; i <= maxRefScan; i++)
   {
      double px = (direction > 0) ? iLow(primarySym, tf, i) : iHigh(primarySym, tf, i);
      double d  = MathAbs(px - sweep.sweptLevel);
      if(d < bestDiff)
      {
         bestDiff      = d;
         refBarPrimary = i;
         if(d <= SymbolInfoDouble(primarySym, SYMBOL_POINT) * 3.0)
            break;
      }
   }
   if(refBarPrimary < 0)
      return(false);

   datetime refTime = iTime(primarySym, tf, refBarPrimary);
   int smtRefShift  = iBarShift(smtSym, tf, refTime, false);
   int smtSwpShift  = iBarShift(smtSym, tf, sweepTime, false);
   if(smtRefShift < 2 || smtSwpShift < 1 || smtRefShift <= smtSwpShift)
      return(false);

   int maxSMT = Bars(smtSym, tf) - 2;
   if(direction > 0)
   {
      double smtRefLow = DBL_MAX;
      for(int k = MathMax(1, smtRefShift - 2); k <= MathMin(maxSMT, smtRefShift + 2); k++)
         if(iLow(smtSym, tf, k) < smtRefLow) smtRefLow = iLow(smtSym, tf, k);

      double smtSwpLow = DBL_MAX;
      for(int k = 1; k <= MathMin(maxSMT, smtSwpShift + 2); k++)
         if(iLow(smtSym, tf, k) < smtSwpLow) smtSwpLow = iLow(smtSym, tf, k);

      return(smtRefLow < DBL_MAX && smtSwpLow > smtRefLow);
   }
   else
   {
      double smtRefHigh = 0.0;
      for(int k = MathMax(1, smtRefShift - 2); k <= MathMin(maxSMT, smtRefShift + 2); k++)
         if(iHigh(smtSym, tf, k) > smtRefHigh) smtRefHigh = iHigh(smtSym, tf, k);

      double smtSwpHigh = 0.0;
      for(int k = 1; k <= MathMin(maxSMT, smtSwpShift + 2); k++)
         if(iHigh(smtSym, tf, k) > smtSwpHigh) smtSwpHigh = iHigh(smtSym, tf, k);

      return(smtRefHigh > 0.0 && smtSwpHigh < smtRefHigh);
   }
}

//+------------------------------------------------------------------+
//| Dealing Range Premium / Discount & Optional OTE (0.618-0.786)    |
//+------------------------------------------------------------------+
bool FUT_CheckDealingRange(const int direction, const double entryPrice,
                           const double rangeLow, const double rangeHigh,
                           const bool requirePD, const bool requireOTE)
{
   if(!requirePD && !requireOTE) return(true);
   if(rangeHigh <= rangeLow)     return(true);

   double span = rangeHigh - rangeLow;
   double eq   = rangeLow + span * 0.50;

   if(direction > 0)
   {
      if(requirePD && entryPrice > eq) return(false);
      if(requireOTE)
      {
         double oteTop    = rangeHigh - span * 0.618;
         double oteBottom = rangeHigh - span * 0.786;
         if(entryPrice > oteTop || entryPrice < oteBottom) return(false);
      }
      return(true);
   }

   if(direction < 0)
   {
      if(requirePD && entryPrice < eq) return(false);
      if(requireOTE)
      {
         double oteBottom = rangeLow + span * 0.618;
         double oteTop    = rangeLow + span * 0.786;
         if(entryPrice < oteBottom || entryPrice > oteTop) return(false);
      }
      return(true);
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Retest-Close Market Fill Dealing-Range Guard (70% / 30% Cap)     |
//+------------------------------------------------------------------+
bool FUT_CheckRetestDealingRange(const int direction, const double fillPrice,
                                 const double rangeLow, const double rangeHigh,
                                 const bool requirePD)
{
   if(!requirePD || rangeHigh <= rangeLow)
      return(true);

   double span = rangeHigh - rangeLow;
   if(direction > 0)
      return(fillPrice <= rangeLow + span * 0.70);
   if(direction < 0)
      return(fillPrice >= rangeHigh - span * 0.70);
   return(false);
}

//+------------------------------------------------------------------+
//| Veto Trade if an UNSWEPT Major External Pool Blocks Path < minRR |
//+------------------------------------------------------------------+
bool FUT_HasBlockingMajorBarrier(const int direction, const double entryPrice,
                                 const double slDist, const double minBarrierRR,
                                 const SFUT_LiquidityPool &pools[], string &outBarrierLabel)
{
   outBarrierLabel = "";
   if(minBarrierRR <= 0.0 || slDist <= 0.0)
      return(false);

   double minClearDist = slDist * minBarrierRR;
   double minNoiseDist = slDist * 0.10;
   int n = ArraySize(pools);

   for(int i = 0; i < n; i++)
   {
      if(!pools[i].isMajor || pools[i].isSwept)
         continue;

      if(direction > 0 && pools[i].isBuySide)
      {
         double d = pools[i].price - entryPrice;
         if(d > minNoiseDist && d < minClearDist)
         {
            outBarrierLabel = pools[i].label;
            return(true);
         }
      }
      else if(direction < 0 && !pools[i].isBuySide)
      {
         double d = entryPrice - pools[i].price;
         if(d > minNoiseDist && d < minClearDist)
         {
            outBarrierLabel = pools[i].label;
            return(true);
         }
      }
   }
   return(false);
}

bool FUT_HasUnsweptOpposingDOL(const int direction, const double entryPrice,
                               const double minDistPrice, const SFUT_LiquidityPool &pools[])
{
   int n = ArraySize(pools);
   for(int i = 0; i < n; i++)
   {
      if(pools[i].isSwept) continue;
      if(direction > 0 && pools[i].isBuySide && (pools[i].price - entryPrice) >= minDistPrice)
         return(true);
      if(direction < 0 && !pools[i].isBuySide && (entryPrice - pools[i].price) >= minDistPrice)
         return(true);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Nearest UNSWEPT Opposing Liquidity Pool Target within [min, max] |
//+------------------------------------------------------------------+
double FUT_FindOpposingLiquidityTarget(const int direction, const double entryPrice,
                                       const double slDist, const double minRR, const double maxRR,
                                       const SFUT_LiquidityPool &pools[])
{
   if(slDist <= 0.0) return(0.0);

   double minD  = slDist * minRR;
   double maxD  = slDist * maxRR;
   double best  = 0.0;
   double bestD = DBL_MAX;

   int n = ArraySize(pools);
   for(int i = 0; i < n; i++)
   {
      if(pools[i].isSwept)
         continue;

      if(direction > 0 && pools[i].isBuySide)
      {
         double d = pools[i].price - entryPrice;
         if(d >= minD && d <= maxD && d < bestD) { bestD = d; best = pools[i].price; }
      }
      else if(direction < 0 && !pools[i].isBuySide)
      {
         double d = entryPrice - pools[i].price;
         if(d >= minD && d <= maxD && d < bestD) { bestD = d; best = pools[i].price; }
      }
   }
   return(best);
}

#endif // __ICT_FUTURES_STRUCTURE_MQH__
