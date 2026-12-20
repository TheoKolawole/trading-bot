//+------------------------------------------------------------------+
//|                                         ICTFutures_Structure.mqh |
//|     Non-Repainting ICT Futures & Index CFD Price Action Engine   |
//|   ONH/ONL, 09:30 ORH/ORL, NY AM, NY Lunch, PDH/PDL, London,      |
//|        Swings, Liquidity Sweeps, Displacement MSS, FVG & OTE     |
//+------------------------------------------------------------------+
#ifndef __ICT_FUTURES_STRUCTURE_MQH__
#define __ICT_FUTURES_STRUCTURE_MQH__

#include <ICTFutures\ICTFutures_Time.mqh>

struct SFUT_LiquidityPool
{
   double   price;
   bool     isBuySide;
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
};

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

void FUT_AddPool(SFUT_LiquidityPool &pools[], const double price, const bool isBuySide,
                 const datetime refTime, const string label)
{
   if(price <= 0.0) return;
   int n = ArraySize(pools);
   ArrayResize(pools, n + 1);
   pools[n].price     = price;
   pools[n].isBuySide = isBuySide;
   pools[n].refTime   = refTime;
   pools[n].label     = label;
}

//+------------------------------------------------------------------+
//| Collect Futures & Equity-Index Priority Liquidity Pools          |
//| Priority: PDH/PDL -> PWH/PWL -> Overnight Globex (ONH/ONL) ->    |
//|   09:30 Opening Range (ORH/ORL) -> NY AM / NY Lunch / London ->  |
//|   Confirmed Structural Swings                                    |
//+------------------------------------------------------------------+
int FUT_CollectLiquidityPools(const string symbol, const ENUM_TIMEFRAMES tf,
                              const datetime currentBrokerTime, const SFUT_TimeConfig &tcfg,
                              const bool usePDHL, const bool usePWHL,
                              const bool useOvernightHL, const bool useOpeningRangeHL,
                              const bool useLondonHL, const bool useNYAMAndLunchHL,
                              const bool useSwings, const int swingLookbackBars,
                              const int swingLeft, const int swingRight,
                              SFUT_LiquidityPool &pools[])
{
   ArrayResize(pools, 0);

   // 1. Previous Completed Day High / Low (PDH / PDL)
   if(usePDHL && Bars(symbol, PERIOD_D1) >= 3)
   {
      datetime d1T = iTime(symbol, PERIOD_D1, 1);
      FUT_AddPool(pools, iHigh(symbol, PERIOD_D1, 1), true,  d1T, "PDH");
      FUT_AddPool(pools, iLow(symbol,  PERIOD_D1, 1), false, d1T, "PDL");
   }

   // 2. Previous Completed Week High / Low (PWH / PWL)
   if(usePWHL && Bars(symbol, PERIOD_W1) >= 3)
   {
      datetime w1T = iTime(symbol, PERIOD_W1, 1);
      FUT_AddPool(pools, iHigh(symbol, PERIOD_W1, 1), true,  w1T, "PWH");
      FUT_AddPool(pools, iLow(symbol,  PERIOD_W1, 1), false, w1T, "PWL");
   }

   // 3. Overnight Globex / Pre-Market High & Low (18:00 NY -> 09:30 NY)
   if(useOvernightHL)
   {
      double onH = 0.0, onL = 0.0;
      datetime onEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 18 * 60, 9 * 60 + 30, onH, onL, onEnd))
      {
         FUT_AddPool(pools, onH, true,  onEnd, "ONH");
         FUT_AddPool(pools, onL, false, onEnd, "ONL");
      }
   }

   // 4. 09:30 Opening Range / Judas Swing High & Low (09:30 NY -> 10:00 NY)
   if(useOpeningRangeHL)
   {
      double orH = 0.0, orL = 0.0;
      datetime orEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 9 * 60 + 30, 10 * 60, orH, orL, orEnd))
      {
         FUT_AddPool(pools, orH, true,  orEnd, "ORH_0930");
         FUT_AddPool(pools, orL, false, orEnd, "ORL_0930");
      }
   }

   // 5. London Session High / Low (02:00 NY -> 05:00 NY)
   if(useLondonHL)
   {
      double lonH = 0.0, lonL = 0.0;
      datetime lonEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 2 * 60, 5 * 60, lonH, lonL, lonEnd))
      {
         FUT_AddPool(pools, lonH, true,  lonEnd, "LONDON_H");
         FUT_AddPool(pools, lonL, false, lonEnd, "LONDON_L");
      }
   }

   // 6. NY AM (09:30-12:00 NY) & NY Lunch (12:00-13:30 NY) High / Low for PM Session raids
   if(useNYAMAndLunchHL)
   {
      double amH = 0.0, amL = 0.0;
      datetime amEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 9 * 60 + 30, 12 * 60, amH, amL, amEnd))
      {
         FUT_AddPool(pools, amH, true,  amEnd, "NYAM_H");
         FUT_AddPool(pools, amL, false, amEnd, "NYAM_L");
      }

      double luH = 0.0, luL = 0.0;
      datetime luEnd = 0;
      if(FUT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 12 * 60, 13 * 60 + 30, luH, luL, luEnd))
      {
         FUT_AddPool(pools, luH, true,  luEnd, "LUNCH_H");
         FUT_AddPool(pools, luL, false, luEnd, "LUNCH_L");
      }
   }

   // 7. Confirmed LTF Structural Swings
   if(useSwings)
   {
      int maxBar   = MathMin(Bars(symbol, tf) - swingLeft - 2, swingLookbackBars);
      int startBar = MathMax(swingRight + 2, 4);
      int hCount = 0, lCount = 0;

      for(int i = startBar; i <= maxBar && (hCount < 6 || lCount < 6); i++)
      {
         if(hCount < 6 && FUT_IsConfirmedSwingHigh(symbol, tf, i, swingLeft, swingRight))
         {
            FUT_AddPool(pools, iHigh(symbol, tf, i), true, iTime(symbol, tf, i), "SWING_H");
            hCount++;
         }
         if(lCount < 6 && FUT_IsConfirmedSwingLow(symbol, tf, i, swingLeft, swingRight))
         {
            FUT_AddPool(pools, iLow(symbol, tf, i), false, iTime(symbol, tf, i), "SWING_L");
            lCount++;
         }
      }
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
                              SFUT_SweepEvent &outSweep)
{
   ZeroMemory(outSweep);
   outSweep.valid = false;

   int poolCount = ArraySize(pools);
   if(poolCount == 0) return(false);

   int maxScan = MathMin(lookbackBars, Bars(symbol, tf) - 5);
   double latestClose = iClose(symbol, tf, 1);

   for(int p = 0; p < poolCount; p++)
   {
      if(!pools[p].isBuySide && directionFilter < 0) continue;
      if(pools[p].isBuySide  && directionFilter > 0) continue;

      for(int b = 1; b <= maxScan; b++)
      {
         datetime bTime = iTime(symbol, tf, b);
         if(pools[p].refTime >= bTime)
            break;

         double bHigh  = iHigh(symbol, tf, b);
         double bLow   = iLow(symbol, tf, b);
         double bClose = iClose(symbol, tf, b);

         if(!pools[p].isBuySide)
         {
            if(bLow <= pools[p].price - minSweepDist)
            {
               bool reclaimed = (bClose > pools[p].price) || (latestClose > pools[p].price);
               if(!requireReclaimClose || reclaimed)
               {
                  bool fresh = true;
                  for(int k = b + 1; k <= b + 48 && k < Bars(symbol, tf) - 2; k++)
                  {
                     if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                     if(iLow(symbol, tf, k) <= pools[p].price - minSweepDist)
                     {
                        fresh = false;
                        break;
                     }
                  }
                  if(!fresh) continue;

                  double extreme = bLow;
                  for(int e = MathMax(1, b - 2); e <= MathMin(maxScan, b + 1); e++)
                     if(iLow(symbol, tf, e) < extreme) extreme = iLow(symbol, tf, e);

                  outSweep.valid         = true;
                  outSweep.direction     = 1;
                  outSweep.sweepBarIndex = b;
                  outSweep.sweepBarTime  = bTime;
                  outSweep.sweptLevel    = pools[p].price;
                  outSweep.sweepExtreme  = extreme;
                  outSweep.poolLabel     = pools[p].label;
                  return(true);
               }
            }
         }
         else
         {
            if(bHigh >= pools[p].price + minSweepDist)
            {
               bool reclaimed = (bClose < pools[p].price) || (latestClose < pools[p].price);
               if(!requireReclaimClose || reclaimed)
               {
                  bool fresh = true;
                  for(int k = b + 1; k <= b + 48 && k < Bars(symbol, tf) - 2; k++)
                  {
                     if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                     if(iHigh(symbol, tf, k) >= pools[p].price + minSweepDist)
                     {
                        fresh = false;
                        break;
                     }
                  }
                  if(!fresh) continue;

                  double extreme = bHigh;
                  for(int e = MathMax(1, b - 2); e <= MathMin(maxScan, b + 1); e++)
                     if(iHigh(symbol, tf, e) > extreme) extreme = iHigh(symbol, tf, e);

                  outSweep.valid         = true;
                  outSweep.direction     = -1;
                  outSweep.sweepBarIndex = b;
                  outSweep.sweepBarTime  = bTime;
                  outSweep.sweptLevel    = pools[p].price;
                  outSweep.sweepExtreme  = extreme;
                  outSweep.poolLabel     = pools[p].label;
                  return(true);
               }
            }
         }
      }
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Detect Displaced Unmitigated Fair Value Gap at 3rd Bar c >= 1    |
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

   if(c < 1 || atrVal <= 0.0 || Bars(symbol, tf) <= c + 3)
      return(false);

   double h1 = iHigh(symbol, tf, c + 2);
   double l1 = iLow(symbol,  tf, c + 2);
   double o2 = iOpen(symbol, tf, c + 1);
   double h2 = iHigh(symbol, tf, c + 1);
   double l2 = iLow(symbol,  tf, c + 1);
   double c2 = iClose(symbol, tf, c + 1);
   double h3 = iHigh(symbol, tf, c);
   double l3 = iLow(symbol,  tf, c);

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

      outFVG.valid         = true;
      outFVG.direction     = 1;
      outFVG.thirdBarIndex = c;
      outFVG.thirdBarTime  = iTime(symbol, tf, c);
      outFVG.zoneHigh      = l3;
      outFVG.zoneLow       = h1;
      outFVG.cePrice       = (l3 + h1) * 0.5;
      outFVG.candle1Low    = l1;
      outFVG.candle1High   = h1;
      outFVG.dispBodyATR   = bodyATR;
      return(true);
   }
   else if(direction < 0)
   {
      if(c2 >= o2) return(false);
      if((l1 - h3) < minGap) return(false);

      for(int k = c - 1; k >= 1; k--)
         if(iClose(symbol, tf, k) > l1) return(false);

      outFVG.valid         = true;
      outFVG.direction     = -1;
      outFVG.thirdBarIndex = c;
      outFVG.thirdBarTime  = iTime(symbol, tf, c);
      outFVG.zoneHigh      = l1;
      outFVG.zoneLow       = h3;
      outFVG.cePrice       = (l1 + h3) * 0.5;
      outFVG.candle1Low    = l1;
      outFVG.candle1High   = h1;
      outFVG.dispBodyATR   = bodyATR;
      return(true);
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Market Structure Shift (MSS): Fresh Closed Break of Swing Point  |
//+------------------------------------------------------------------+
bool FUT_ConfirmMSS(const string symbol, const ENUM_TIMEFRAMES tf,
                    const int direction, const int fvgThirdBar,
                    const int maxSwingsLookback, const int swingLeft, const int swingRight,
                    double &outMSSLevel)
{
   outMSSLevel = 0.0;

   int searchStart = MathMax(fvgThirdBar + 2, swingRight + 1);
   int searchEnd   = MathMin(Bars(symbol, tf) - swingLeft - 2, fvgThirdBar + maxSwingsLookback);

   double brokenLevel = 0.0;
   int    swingBar    = -1;

   for(int i = searchStart; i <= searchEnd; i++)
   {
      if(direction > 0 && FUT_IsConfirmedSwingHigh(symbol, tf, i, swingLeft, swingRight))
      {
         brokenLevel = iHigh(symbol, tf, i);
         swingBar    = i;
         break;
      }
      if(direction < 0 && FUT_IsConfirmedSwingLow(symbol, tf, i, swingLeft, swingRight))
      {
         brokenLevel = iLow(symbol, tf, i);
         swingBar    = i;
         break;
      }
   }

   if(swingBar < 0 || brokenLevel <= 0.0)
      return(false);

   bool brokeWithClose = false;
   for(int b = fvgThirdBar + 1; b >= 1; b--)
   {
      double cl = iClose(symbol, tf, b);
      if(direction > 0 && cl > brokenLevel) { brokeWithClose = true; break; }
      if(direction < 0 && cl < brokenLevel) { brokeWithClose = true; break; }
   }
   if(!brokeWithClose)
      return(false);

   for(int prev = swingBar - 1; prev >= fvgThirdBar + 2; prev--)
   {
      double cl = iClose(symbol, tf, prev);
      if(direction > 0 && cl > brokenLevel) return(false);
      if(direction < 0 && cl < brokenLevel) return(false);
   }

   outMSSLevel = brokenLevel;
   return(true);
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
//| Nearest Opposing Liquidity Pool Target within [minRR, maxRR]     |
//+------------------------------------------------------------------+
double FUT_FindOpposingLiquidityTarget(const int direction, const double entryPrice,
                                       const double slDist, const double minRR, const double maxRR,
                                       const SFUT_LiquidityPool &pools[])
{
   if(slDist <= 0.0) return(0.0);

   double minD = slDist * minRR;
   double maxD = slDist * maxRR;
   double best = 0.0;
   double bestD = DBL_MAX;

   int n = ArraySize(pools);
   for(int i = 0; i < n; i++)
   {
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
