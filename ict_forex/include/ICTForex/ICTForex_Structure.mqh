//+------------------------------------------------------------------+
//|                                                ICTForex_Structure.mqh |
//|     Non-Repainting ICT Price Action Engine: Swings, Liquidity    |
//|      Pools, Liquidity Sweeps, Displacement + MSS, FVG & OTE      |
//+------------------------------------------------------------------+
#ifndef __ICT_STRUCTURE_MQH__
#define __ICT_STRUCTURE_MQH__

#include <ICTForex\ICTForex_Time.mqh>

//+------------------------------------------------------------------+
//| Core ICT Data Structures                                         |
//+------------------------------------------------------------------+
struct SICT_SwingPoint
{
   int      barIndex;
   datetime barTime;
   double   price;
   bool     isHigh;
};

struct SICT_LiquidityPool
{
   double   price;
   bool     isBuySide;  // true = BSL (High / stops above), false = SSL (Low / stops below)
   datetime refTime;
   string   label;
};

struct SICT_SweepEvent
{
   bool     valid;
   int      direction;     // +1 = SSL swept (bullish setup), -1 = BSL swept (bearish setup)
   int      sweepBarIndex; // Bar index where sweep occurred
   datetime sweepBarTime;
   double   sweptLevel;    // The liquidity pool level that was raided
   double   sweepExtreme;  // Exact extreme wick (Low for bullish, High for bearish)
   string   poolLabel;
};

struct SICT_FVG
{
   bool     valid;
   int      direction;     // +1 = Bullish FVG, -1 = Bearish FVG
   int      thirdBarIndex; // Index c of the 3-candle FVG (bars c+2, c+1, c; c >= 1)
   datetime thirdBarTime;
   double   zoneHigh;      // Top of FVG
   double   zoneLow;       // Bottom of FVG
   double   cePrice;       // Consequent Encroachment (50% midpoint)
   double   candle1Low;    // Low of candle c+2 (for bullish structural SL)
   double   candle1High;   // High of candle c+2 (for bearish structural SL)
   double   dispBodyATR;   // Middle candle [c+1] body / ATR ratio
};

struct SICT_Setup
{
   bool     valid;
   int      direction;         // +1 Buy, -1 Sell
   datetime setupTime;         // Bar time when setup was confirmed
   double   mssLevel;          // Structural swing price broken by displacement
   double   sweepLevel;        // Swept liquidity level (0 if sweep not required)
   double   sweepExtreme;      // Extreme wick of sweep / leg origin
   string   sweepLabel;
   double   rangeLow;          // Dealing range low (for discount/premium/OTE)
   double   rangeHigh;         // Dealing range high
   SICT_FVG fvg;               // Associated displacement Fair Value Gap
   double   opposingLiquidity; // Nearest opposing liquidity target (0 if none found)
};

//+------------------------------------------------------------------+
//| Non-Repainting Fractal Swing High / Low Checks                   |
//| Only valid when barIdx >= swingRight + 1 (all right bars closed) |
//+------------------------------------------------------------------+
bool ICT_IsConfirmedSwingHigh(const string symbol, const ENUM_TIMEFRAMES tf,
                              const int barIdx, const int swingLeft, const int swingRight)
{
   if(barIdx < swingRight + 1)
      return(false);

   double h = iHigh(symbol, tf, barIdx);
   if(h <= 0.0) return(false);

   for(int l = 1; l <= swingLeft; l++)
   {
      if(iHigh(symbol, tf, barIdx + l) > h)
         return(false);
   }
   for(int r = 1; r <= swingRight; r++)
   {
      if(iHigh(symbol, tf, barIdx - r) >= h)
         return(false);
   }
   return(true);
}

bool ICT_IsConfirmedSwingLow(const string symbol, const ENUM_TIMEFRAMES tf,
                             const int barIdx, const int swingLeft, const int swingRight)
{
   if(barIdx < swingRight + 1)
      return(false);

   double l = iLow(symbol, tf, barIdx);
   if(l <= 0.0) return(false);

   for(int lf = 1; lf <= swingLeft; lf++)
   {
      if(iLow(symbol, tf, barIdx + lf) < l)
         return(false);
   }
   for(int r = 1; r <= swingRight; r++)
   {
      if(iLow(symbol, tf, barIdx - r) <= l)
         return(false);
   }
   return(true);
}

//+------------------------------------------------------------------+
//| Collect Key Liquidity Pools (PDH/PDL, PWH/PWL, Asian, London,    |
//| and Confirmed Structural Swings) strictly from closed history    |
//+------------------------------------------------------------------+
void ICT_AddPool(SICT_LiquidityPool &pools[], const double price, const bool isBuySide,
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

int ICT_CollectLiquidityPools(const string symbol, const ENUM_TIMEFRAMES tf,
                              const datetime currentBrokerTime, const SICT_TimeConfig &tcfg,
                              const bool usePDHL, const bool usePWHL,
                              const bool useAsianHL, const bool useLondonHL,
                              const bool useSwings, const int swingLookbackBars,
                              const int swingLeft, const int swingRight,
                              SICT_LiquidityPool &pools[])
{
   ArrayResize(pools, 0);

   // 1. Previous Day High / Low (completed D1 bar [1])
   if(usePDHL && Bars(symbol, PERIOD_D1) >= 3)
   {
      datetime d1Time = iTime(symbol, PERIOD_D1, 1);
      ICT_AddPool(pools, iHigh(symbol, PERIOD_D1, 1), true,  d1Time, "PDH");
      ICT_AddPool(pools, iLow(symbol,  PERIOD_D1, 1), false, d1Time, "PDL");
   }

   // 2. Previous Week High / Low (completed W1 bar [1])
   if(usePWHL && Bars(symbol, PERIOD_W1) >= 3)
   {
      datetime w1Time = iTime(symbol, PERIOD_W1, 1);
      ICT_AddPool(pools, iHigh(symbol, PERIOD_W1, 1), true,  w1Time, "PWH");
      ICT_AddPool(pools, iLow(symbol,  PERIOD_W1, 1), false, w1Time, "PWL");
   }

   // 3. Completed Asian Session High / Low (20:00 - 00:00 NY)
   if(useAsianHL)
   {
      double aH = 0.0, aL = 0.0;
      datetime aEnd = 0;
      if(ICT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 20 * 60, 0, aH, aL, aEnd))
      {
         ICT_AddPool(pools, aH, true,  aEnd, "ASIAN_H");
         ICT_AddPool(pools, aL, false, aEnd, "ASIAN_L");
      }
   }

   // 4. Completed London Session High / Low (02:00 - 05:00 NY)
   if(useLondonHL)
   {
      double lH = 0.0, lL = 0.0;
      datetime lEnd = 0;
      if(ICT_GetCompletedNYSessionRange(symbol, tf, currentBrokerTime, tcfg, 2 * 60, 5 * 60, lH, lL, lEnd))
      {
         ICT_AddPool(pools, lH, true,  lEnd, "LONDON_H");
         ICT_AddPool(pools, lL, false, lEnd, "LONDON_L");
      }
   }

   // 5. Confirmed Swing Highs & Swing Lows (formed at least 3 bars ago so they aren't the sweep candle itself)
   if(useSwings)
   {
      int maxBar = MathMin(Bars(symbol, tf) - swingLeft - 2, swingLookbackBars);
      int startBar = MathMax(swingRight + 2, 4);
      int highsAdded = 0, lowsAdded = 0;

      for(int i = startBar; i <= maxBar && (highsAdded < 6 || lowsAdded < 6); i++)
      {
         if(highsAdded < 6 && ICT_IsConfirmedSwingHigh(symbol, tf, i, swingLeft, swingRight))
         {
            ICT_AddPool(pools, iHigh(symbol, tf, i), true, iTime(symbol, tf, i), "SWING_H");
            highsAdded++;
         }
         if(lowsAdded < 6 && ICT_IsConfirmedSwingLow(symbol, tf, i, swingLeft, swingRight))
         {
            ICT_AddPool(pools, iLow(symbol, tf, i), false, iTime(symbol, tf, i), "SWING_L");
            lowsAdded++;
         }
      }
   }

   return(ArraySize(pools));
}

//+------------------------------------------------------------------+
//| Detect Most Recent Valid Liquidity Sweep within lookback window  |
//| directionFilter: +1 SSL (Buy), -1 BSL (Sell), 0 Either           |
//+------------------------------------------------------------------+
bool ICT_DetectLiquiditySweep(const string symbol, const ENUM_TIMEFRAMES tf,
                              const SICT_LiquidityPool &pools[],
                              const int lookbackBars, const double minSweepDist,
                              const bool requireReclaimClose, const int directionFilter,
                              SICT_SweepEvent &outSweep)
{
   ZeroMemory(outSweep);
   outSweep.valid = false;

   int poolCount = ArraySize(pools);
   if(poolCount == 0) return(false);

   int maxScan = MathMin(lookbackBars, Bars(symbol, tf) - 5);

   // Scan pools in priority order (PDH/PDL, PWH/PWL, Asian, London, then Swings)
   // and find the freshest un-raided sweep within [1 .. maxScan]
   for(int p = 0; p < poolCount; p++)
   {
      if(!pools[p].isBuySide && directionFilter < 0) continue;
      if(pools[p].isBuySide  && directionFilter > 0) continue;

      double latestClose = iClose(symbol, tf, 1);

      for(int b = 1; b <= maxScan; b++)
      {
         datetime bTime  = iTime(symbol, tf, b);
         if(pools[p].refTime >= bTime)
            break; // Older bars are also <= refTime

         double bHigh  = iHigh(symbol, tf, b);
         double bLow   = iLow(symbol, tf, b);
         double bClose = iClose(symbol, tf, b);

         // Bullish setup: Sell-Side Liquidity (SSL) swept below pool price
         if(!pools[p].isBuySide)
         {
            if(bLow <= pools[p].price - minSweepDist)
            {
               bool reclaimed = (bClose > pools[p].price) || (latestClose > pools[p].price);
               if(!requireReclaimClose || reclaimed)
               {
                  // Ensure pool wasn't already raided prior to bar b (back to refTime, max 48 bars)
                  bool freshPool = true;
                  for(int k = b + 1; k <= b + 48 && k < Bars(symbol, tf) - 2; k++)
                  {
                     if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                     if(iLow(symbol, tf, k) <= pools[p].price - minSweepDist)
                     {
                        freshPool = false;
                        break;
                     }
                  }
                  if(!freshPool) continue;

                  // Find the absolute lowest wick in the sweep cluster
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
         // Bearish setup: Buy-Side Liquidity (BSL) swept above pool price
         else
         {
            if(bHigh >= pools[p].price + minSweepDist)
            {
               bool reclaimed = (bClose < pools[p].price) || (latestClose < pools[p].price);
               if(!requireReclaimClose || reclaimed)
               {
                  bool freshPool = true;
                  for(int k = b + 1; k <= b + 48 && k < Bars(symbol, tf) - 2; k++)
                  {
                     if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                     if(iHigh(symbol, tf, k) >= pools[p].price + minSweepDist)
                     {
                        freshPool = false;
                        break;
                     }
                  }
                  if(!freshPool) continue;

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
//| Check Valid Displaced Fair Value Gap at 3rd candle index c >= 1  |
//| 3-candle structure: [c+2] (candle 1), [c+1] (impulse), [c] (3rd) |
//+------------------------------------------------------------------+
bool ICT_DetectFVGAtBar(const string symbol, const ENUM_TIMEFRAMES tf,
                        const int c, const int direction,
                        const double atrVal, const double pipSize,
                        const double minGapATR, const double minGapPips,
                        const double minDispBodyATR, const double minBodyToRangeRatio,
                        SICT_FVG &outFVG)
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

   if(bodyATR < minDispBodyATR || bodyRatio < minBodyToRangeRatio)
      return(false);

   double minGap = MathMax(atrVal * minGapATR, pipSize * minGapPips);

   if(direction > 0)
   {
      // Bullish displacement candle + gap between High[c+2] and Low[c]
      if(c2 <= o2) return(false);
      double gap = l3 - h1;
      if(gap < minGap) return(false);

      // Verify FVG has not already been invalidated (closed below bottom edge) between c-1 and 1
      for(int k = c - 1; k >= 1; k--)
      {
         if(iClose(symbol, tf, k) < h1)
            return(false);
      }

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
      // Bearish displacement candle + gap between Low[c+2] and High[c]
      if(c2 >= o2) return(false);
      double gap = l1 - h3;
      if(gap < minGap) return(false);

      for(int k = c - 1; k >= 1; k--)
      {
         if(iClose(symbol, tf, k) > l1)
            return(false);
      }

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
//| Check Market Structure Shift (MSS): Closed break of most recent  |
//| opposing confirmed swing point before bar [breakEndBar]          |
//+------------------------------------------------------------------+
bool ICT_ConfirmMSS(const string symbol, const ENUM_TIMEFRAMES tf,
                    const int direction, const int fvgThirdBar,
                    const int maxSwingsLookback, const int swingLeft, const int swingRight,
                    double &outMSSLevel)
{
   outMSSLevel = 0.0;

   // Search for the most recent confirmed opposing swing formed strictly BEFORE the FVG impulse candle (fvgThirdBar + 2)
   int searchStart = MathMax(fvgThirdBar + 2, swingRight + 1);
   int searchEnd   = MathMin(Bars(symbol, tf) - swingLeft - 2, fvgThirdBar + maxSwingsLookback);

   double brokenLevel = 0.0;
   int    swingBar    = -1;

   for(int i = searchStart; i <= searchEnd; i++)
   {
      if(direction > 0)
      {
         if(ICT_IsConfirmedSwingHigh(symbol, tf, i, swingLeft, swingRight))
         {
            brokenLevel = iHigh(symbol, tf, i);
            swingBar    = i;
            break;
         }
      }
      else if(direction < 0)
      {
         if(ICT_IsConfirmedSwingLow(symbol, tf, i, swingLeft, swingRight))
         {
            brokenLevel = iLow(symbol, tf, i);
            swingBar    = i;
            break;
         }
      }
   }

   if(swingBar < 0 || brokenLevel <= 0.0)
      return(false);

   // Require a CLOSED candle between fvgThirdBar+1 (impulse) and bar [1] to close strictly beyond the MSS swing
   bool brokeWithClose = false;
   for(int b = fvgThirdBar + 1; b >= 1; b--)
   {
      double cl = iClose(symbol, tf, b);
      if(direction > 0 && cl > brokenLevel) { brokeWithClose = true; break; }
      if(direction < 0 && cl < brokenLevel) { brokeWithClose = true; break; }
   }

   if(!brokeWithClose)
      return(false);

   // Verify the swing wasn't already broken earlier (between swingBar-1 and fvgThirdBar+2)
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
//| Check Premium / Discount and Optional OTE (0.618 - 0.786 Fib)    |
//+------------------------------------------------------------------+
bool ICT_CheckDealingRange(const int direction, const double entryPrice,
                           const double rangeLow, const double rangeHigh,
                           const bool requirePD, const bool requireOTE)
{
   if(!requirePD && !requireOTE)
      return(true);
   if(rangeHigh <= rangeLow)
      return(true);

   double span = rangeHigh - rangeLow;
   double eq   = rangeLow + span * 0.50;

   if(direction > 0)
   {
      if(requirePD && entryPrice > eq)
         return(false);
      if(requireOTE)
      {
         // Bullish retracement from high toward low: 0.618..0.786 pullback = 0.214..0.382 from rangeLow
         double oteTop    = rangeHigh - span * 0.618;
         double oteBottom = rangeHigh - span * 0.786;
         if(entryPrice > oteTop || entryPrice < oteBottom)
            return(false);
      }
      return(true);
   }

   if(direction < 0)
   {
      if(requirePD && entryPrice < eq)
         return(false);
      if(requireOTE)
      {
         double oteBottom = rangeLow + span * 0.618;
         double oteTop    = rangeLow + span * 0.786;
         if(entryPrice < oteBottom || entryPrice > oteTop)
            return(false);
      }
      return(true);
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Find Nearest Opposing Liquidity Target within [minRR, maxRR]     |
//+------------------------------------------------------------------+
double ICT_FindOpposingLiquidityTarget(const int direction, const double entryPrice,
                                       const double slDist, const double minRR, const double maxRR,
                                       const SICT_LiquidityPool &pools[])
{
   if(slDist <= 0.0) return(0.0);

   double minTargetDist = slDist * minRR;
   double maxTargetDist = slDist * maxRR;
   double bestTarget    = 0.0;
   double bestDist      = DBL_MAX;

   int n = ArraySize(pools);
   for(int i = 0; i < n; i++)
   {
      if(direction > 0 && pools[i].isBuySide)
      {
         double d = pools[i].price - entryPrice;
         if(d >= minTargetDist && d <= maxTargetDist && d < bestDist)
         {
            bestDist   = d;
            bestTarget = pools[i].price;
         }
      }
      else if(direction < 0 && !pools[i].isBuySide)
      {
         double d = entryPrice - pools[i].price;
         if(d >= minTargetDist && d <= maxTargetDist && d < bestDist)
         {
            bestDist   = d;
            bestTarget = pools[i].price;
         }
      }
   }

   return(bestTarget);
}

#endif // __ICT_STRUCTURE_MQH__
