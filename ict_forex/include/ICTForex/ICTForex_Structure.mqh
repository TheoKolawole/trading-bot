//+------------------------------------------------------------------+
//|                                           ICTForex_Structure.mqh |
//|   Non-Repainting ICT Price Action Engine v1.20: True NY PDH/PDL, |
//|   MTF Swings & EQH/EQL, Full-History Sweep Freshness, Turtle-Soup|
//|   Reclaim, Sweep-Anchored V-Reversal MSS, OB+FVG, SMT & Barriers |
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
   bool     isMajor;    // true = External/Session/EQH/EQL pool (barrier & primary DOL)
   bool     isSwept;    // true = Already raided prior to current closed bar [1]
   datetime refTime;    // Broker timestamp when pool was finalized
   string   label;
};

struct SICT_SweepEvent
{
   bool     valid;
   int      direction;     // +1 = SSL swept (bullish setup), -1 = BSL swept (bearish setup)
   int      sweepBarIndex; // Bar index where sweep occurred
   datetime sweepBarTime;
   double   sweptLevel;    // The liquidity pool level that was raided
   double   sweepExtreme;  // Exact extreme wick across full sweep cluster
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
   bool     hasOBConfluence; // Overlaps sweep-origin Order Block candle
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
   double   opposingLiquidity; // Nearest unswept opposing liquidity target (0 if none)
   bool     hasSMT;            // Cross-pair Smart Money Technique divergence detected
};

//+------------------------------------------------------------------+
//| Fast Zero-Handle Closed-Bar True Range Average (for MTF / EQHL)  |
//+------------------------------------------------------------------+
double ICT_CalcSimpleATR(const string symbol, const ENUM_TIMEFRAMES tf,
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
//| Check if a Liquidity Pool Was Already Swept Prior to Bar [1]     |
//| (Used to filter already-raided opposing DOL & barrier targets)   |
//+------------------------------------------------------------------+
bool ICT_IsPoolAlreadySwept(const string symbol, const ENUM_TIMEFRAMES ltf,
                            const double price, const bool isBuySide,
                            const datetime refTime, const double tolPrice)
{
   int maxScan = MathMin(Bars(symbol, ltf) - 2, 2200);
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

//+------------------------------------------------------------------+
//| Add Pool & Compute Current Swept State                           |
//+------------------------------------------------------------------+
void ICT_AddPool(const string symbol, const ENUM_TIMEFRAMES ltf,
                 SICT_LiquidityPool &pools[], const double price,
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
   pools[n].isSwept   = ICT_IsPoolAlreadySwept(symbol, ltf, price, isBuySide, refTime, sweepTol);
}

//+------------------------------------------------------------------+
//| Collect Key Liquidity Pools: True 17:00-NY PDH/PDL, PWH/PWL,     |
//| MTF Relative Equal Highs/Lows (EQH/EQL), Same-Day Asian/London,  |
//| and Confirmed MTF/LTF Structural Swings                          |
//+------------------------------------------------------------------+
int ICT_CollectLiquidityPools(const string symbol, const ENUM_TIMEFRAMES ltf,
                              const datetime currentBrokerTime, const SICT_TimeConfig &tcfg,
                              const bool usePDHL, const bool usePWHL,
                              const bool useAsianHL, const bool useLondonHL,
                              const bool useSwings, const int swingLookbackBars,
                              const int swingLeft, const int swingRight,
                              SICT_LiquidityPool &pools[],
                              const ENUM_TIMEFRAMES structureTF = PERIOD_CURRENT,
                              const bool useEQHL = true,
                              const double eqhlTolATR = 0.20)
{
   ArrayResize(pools, 0);

   ENUM_TIMEFRAMES sTF = (structureTF == PERIOD_CURRENT || PeriodSeconds(structureTF) < PeriodSeconds(ltf))
                         ? ltf : structureTF;
   double point    = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double sweepTol = MathMax(point * 2.0, ICT_CalcSimpleATR(symbol, ltf, 14, 1) * 0.03);

   // 1. True 17:00-NY Previous Trading Day High / Low (immune to GMT+0 Sunday candle bug)
   if(usePDHL)
   {
      double pdh = 0.0, pdl = 0.0;
      datetime pdEnd = 0;
      if(ICT_GetPreviousNYTradingDayHL(symbol, currentBrokerTime, tcfg, pdh, pdl, pdEnd))
      {
         ICT_AddPool(symbol, ltf, pools, pdh, true,  true, pdEnd, "PDH", sweepTol);
         ICT_AddPool(symbol, ltf, pools, pdl, false, true, pdEnd, "PDL", sweepTol);
      }
   }

   // 2. Previous Completed Week High / Low (finalized at current W1[0] open)
   if(usePWHL && Bars(symbol, PERIOD_W1) >= 3)
   {
      datetime w1FinalTime = iTime(symbol, PERIOD_W1, 0);
      if(w1FinalTime == 0) w1FinalTime = iTime(symbol, PERIOD_W1, 1) + 5 * 86400;
      ICT_AddPool(symbol, ltf, pools, iHigh(symbol, PERIOD_W1, 1), true,  true, w1FinalTime, "PWH", sweepTol);
      ICT_AddPool(symbol, ltf, pools, iLow(symbol,  PERIOD_W1, 1), false, true, w1FinalTime, "PWL", sweepTol);
   }

   // Pre-scan confirmed swings on sTF so EQH/EQL can be prioritized ahead of single swings
   SICT_SwingPoint sHighs[], sLows[];
   ArrayResize(sHighs, 0);
   ArrayResize(sLows, 0);

   if(useSwings || useEQHL)
   {
      // Minimum bar delay so recent sweep candle itself is not treated as an old pool
      int minAgeSec = MathMax(PeriodSeconds(ltf) * 3, PeriodSeconds(sTF) * (swingRight + 1));
      int maxBar    = MathMin(Bars(symbol, sTF) - swingLeft - 2, swingLookbackBars);
      int startBar  = swingRight + 1;

      for(int i = startBar; i <= maxBar && (ArraySize(sHighs) < 10 || ArraySize(sLows) < 10); i++)
      {
         datetime bt = iTime(symbol, sTF, i);
         if(bt == 0) break;
         // Swing right-side confirmation completed at bt + (swingRight + 1) * PeriodSeconds(sTF)
         datetime confirmedAt = bt + (datetime)(swingRight * PeriodSeconds(sTF));
         if((currentBrokerTime - bt) < minAgeSec)
            continue;

         if(ArraySize(sHighs) < 10 && ICT_IsConfirmedSwingHigh(symbol, sTF, i, swingLeft, swingRight))
         {
            int nh = ArraySize(sHighs);
            ArrayResize(sHighs, nh + 1);
            sHighs[nh].barIndex = i;
            sHighs[nh].barTime  = confirmedAt;
            sHighs[nh].price    = iHigh(symbol, sTF, i);
            sHighs[nh].isHigh   = true;
         }
         if(ArraySize(sLows) < 10 && ICT_IsConfirmedSwingLow(symbol, sTF, i, swingLeft, swingRight))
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

   // 3. Relative Equal Highs / Equal Lows (EQH / EQL — premier ICT retail stop clusters)
   if(useEQHL)
   {
      double sATR = ICT_CalcSimpleATR(symbol, sTF, 14, 1);
      double tol  = (sATR > 0.0) ? (sATR * MathMax(0.05, eqhlTolATR)) : (point * 30.0);

      int eqhAdded = 0;
      for(int a = 0; a < ArraySize(sHighs) && eqhAdded < 2; a++)
      {
         for(int b = a + 1; b < ArraySize(sHighs); b++)
         {
            if(MathAbs(sHighs[a].price - sHighs[b].price) <= tol)
            {
               double eqPrice = MathMax(sHighs[a].price, sHighs[b].price);
               // Verify no bar between b and a raided well above eqPrice
               bool cleanBetween = true;
               for(int m = sHighs[a].barIndex + 1; m < sHighs[b].barIndex; m++)
               {
                  if(iHigh(symbol, sTF, m) > eqPrice + tol * 0.5)
                  {
                     cleanBetween = false;
                     break;
                  }
               }
               if(cleanBetween)
               {
                  ICT_AddPool(symbol, ltf, pools, eqPrice, true, false, sHighs[a].barTime, "EQH", sweepTol);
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
                  if(iLow(symbol, sTF, m) < eqPrice - tol * 0.5)
                  {
                     cleanBetween = false;
                     break;
                  }
               }
               if(cleanBetween)
               {
                  ICT_AddPool(symbol, ltf, pools, eqPrice, false, false, sLows[a].barTime, "EQL", sweepTol);
                  eqlAdded++;
                  break;
               }
            }
         }
      }
   }

   // 4. Same-NY-Day Completed Asian Session High / Low (20:00 - 00:00 NY)
   if(useAsianHL)
   {
      double aH = 0.0, aL = 0.0;
      datetime aEnd = 0;
      if(ICT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 20 * 60, 0, aH, aL, aEnd, true))
      {
         ICT_AddPool(symbol, ltf, pools, aH, true,  true, aEnd, "ASIAN_H", sweepTol);
         ICT_AddPool(symbol, ltf, pools, aL, false, true, aEnd, "ASIAN_L", sweepTol);
      }
   }

   // 5. Same-NY-Day Completed London Session High / Low (02:00 - 05:00 NY; only active >= 05:00 NY today!)
   if(useLondonHL)
   {
      double lH = 0.0, lL = 0.0;
      datetime lEnd = 0;
      if(ICT_GetCompletedNYSessionRange(symbol, ltf, currentBrokerTime, tcfg, 2 * 60, 5 * 60, lH, lL, lEnd, true))
      {
         ICT_AddPool(symbol, ltf, pools, lH, true,  true, lEnd, "LONDON_H", sweepTol);
         ICT_AddPool(symbol, ltf, pools, lL, false, true, lEnd, "LONDON_L", sweepTol);
      }
   }

   // 6. Confirmed Structural Swings (MTF or LTF)
   if(useSwings)
   {
      int hLim = MathMin(ArraySize(sHighs), 6);
      int lLim = MathMin(ArraySize(sLows),  6);
      for(int i = 0; i < hLim; i++)
         ICT_AddPool(symbol, ltf, pools, sHighs[i].price, true,  false, sHighs[i].barTime, "SWING_H", sweepTol);
      for(int i = 0; i < lLim; i++)
         ICT_AddPool(symbol, ltf, pools, sLows[i].price,  false, false, sLows[i].barTime,  "SWING_L", sweepTol);
   }

   return(ArraySize(pools));
}

//+------------------------------------------------------------------+
//| Detect Most Recent Valid Liquidity Sweep within lookback window  |
//| Fixes: (1) Full history scan back to refTime (no 48-bar cutoff), |
//| (2) Full sweep-cluster extreme scan [1..clusterStart+1], and     |
//| (3) Anti-breakdown filter (rejects runaway trend crashes)        |
//+------------------------------------------------------------------+
bool ICT_DetectLiquiditySweep(const string symbol, const ENUM_TIMEFRAMES tf,
                              const SICT_LiquidityPool &pools[],
                              const int lookbackBars, const double minSweepDist,
                              const bool requireReclaimClose, const int directionFilter,
                              SICT_SweepEvent &outSweep,
                              const int minSweepBar = 1)
{
   ZeroMemory(outSweep);
   outSweep.valid = false;

   int poolCount = ArraySize(pools);
   if(poolCount == 0) return(false);

   int totalBars = Bars(symbol, tf);
   int maxScan   = MathMin(lookbackBars, totalBars - 5);
   int startBar  = MathMax(1, minSweepBar);
   if(maxScan < startBar) return(false);

   double ltfATR        = ICT_CalcSimpleATR(symbol, tf, 14, 1);
   double strictBreak   = (ltfATR > 0.0) ? (ltfATR * 2.0) : DBL_MAX;
   double runawayBreak  = (ltfATR > 0.0) ? (ltfATR * 3.5) : DBL_MAX;
   double latestClose   = iClose(symbol, tf, 1);

   // Prioritize major external/session pools across [startBar..maxScan] before local swings
   for(int pass = 0; pass < 2; pass++)
   {
      bool wantMajor = (pass == 0);
      for(int b = startBar; b <= maxScan; b++)
      {
         datetime bTime = iTime(symbol, tf, b);
         if(bTime == 0)
            break;

         double bHigh  = iHigh(symbol, tf, b);
         double bLow   = iLow(symbol,  tf, b);
         double bClose = iClose(symbol, tf, b);

         for(int p = 0; p < poolCount; p++)
         {
            if(pools[p].isMajor != wantMajor) continue;
            if(!pools[p].isBuySide && directionFilter < 0) continue;
            if(pools[p].isBuySide  && directionFilter > 0) continue;
            if(pools[p].refTime >= bTime) continue;

            double lvl = pools[p].price;

            // Bullish setup: Sell-Side Liquidity (SSL) swept below pool price
            if(!pools[p].isBuySide)
            {
               if(bLow <= lvl - minSweepDist)
               {
                  // 1. Full freshness check back to refTime (eliminates 48-bar amnesia bug!)
                  bool freshPool = true;
                  int maxFresh   = MathMin(totalBars - 2, b + 2200);
                  for(int k = b + 1; k <= maxFresh; k++)
                  {
                     if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                     if(iLow(symbol, tf, k) <= lvl - minSweepDist)
                     {
                        freshPool = false;
                        break;
                     }
                  }
                  if(!freshPool)
                     continue;

                  // 2. Surgical sweep-extreme scan [b-2..b+1] + optional reclaim / extreme crash check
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
            // Bearish setup: Buy-Side Liquidity (BSL) swept above pool price
            else
            {
               if(bHigh >= lvl + minSweepDist)
               {
                  bool freshPool = true;
                  int maxFresh   = MathMin(totalBars - 2, b + 2200);
                  for(int k = b + 1; k <= maxFresh; k++)
                  {
                     if(iTime(symbol, tf, k) <= pools[p].refTime) break;
                     if(iHigh(symbol, tf, k) >= lvl + minSweepDist)
                     {
                        freshPool = false;
                        break;
                     }
                  }
                  if(!freshPool)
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
   }

   return(false);
}

//+------------------------------------------------------------------+
//| Check Valid Displaced Fair Value Gap at 3rd candle index c >= 1  |
//| Includes ICT Order Block (last opposing candle) overlap flag     |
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

   if(bodyATR < minDispBodyATR || bodyRatio < minBodyToRangeRatio)
      return(false);

   double minGap = MathMax(atrVal * minGapATR, pipSize * minGapPips);

   if(direction > 0)
   {
      if(c2 <= o2) return(false);
      double gap = l3 - h1;
      if(gap < minGap) return(false);

      // Verify FVG has not already been invalidated (closed below bottom edge) between c-1 and 1
      for(int k = c - 1; k >= 1; k--)
      {
         if(iClose(symbol, tf, k) < h1)
            return(false);
      }

      // Check Order Block confluence (last down-close candle at c+2 or c+3 adjoining FVG origin)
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
      double gap = l1 - h3;
      if(gap < minGap) return(false);

      for(int k = c - 1; k >= 1; k--)
      {
         if(iClose(symbol, tf, k) > l1)
            return(false);
      }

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
//| Check Pre-Impulse Opposing Swing Point (Fixes V-Reversal Bug #4) |
//| Right-side checks stop before impulse bar [impulseBar] so a sharp|
//| 1-bar sweep + explosive displacement candle never disqualifies   |
//| the immediate pre-sweep swing high/low at [impulseBar + 2]!      |
//+------------------------------------------------------------------+
bool ICT_IsPreImpulseOpposingSwing(const string symbol, const ENUM_TIMEFRAMES tf,
                                   const int barIdx, const int impulseBar,
                                   const int swingLeft, const int swingRight,
                                   const bool isHigh)
{
   // Require at least 1 dip/bounce bar strictly between barIdx and impulseBar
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
//| Check Market Structure Shift (MSS): Closed break of pre-impulse  |
//| opposing swing anchored around the sweep leg (V or W reversal)   |
//+------------------------------------------------------------------+
bool ICT_ConfirmMSS(const string symbol, const ENUM_TIMEFRAMES tf,
                    const int direction, const int fvgThirdBar,
                    const int maxSwingsLookback, const int swingLeft, const int swingRight,
                    double &outMSSLevel, const int sweepBarIndex = 0)
{
   outMSSLevel = 0.0;

   int impulseBar  = fvgThirdBar + 1;
   int searchStart = impulseBar + 1;
   int searchEnd   = MathMin(Bars(symbol, tf) - swingLeft - 2, fvgThirdBar + maxSwingsLookback);
   if(searchEnd < searchStart)
      return(false);

   double brokenLevel = 0.0;
   int    swingBar    = -1;

   // Confirmed fractal swing MSS, plus V-reversal pre-impulse opposing swing when sweep-anchored
   for(int i = searchStart; i <= searchEnd; i++)
   {
      if(direction > 0)
      {
         bool isConfirmed = ICT_IsConfirmedSwingHigh(symbol, tf, i, swingLeft, swingRight);
         bool isVReversal = (!isConfirmed && sweepBarIndex > 0 &&
                             i >= impulseBar + 2 && i <= sweepBarIndex + 4 &&
                             ICT_IsPreImpulseOpposingSwing(symbol, tf, i, impulseBar, swingLeft, swingRight, true));
         if(isConfirmed || isVReversal)
         {
            brokenLevel = iHigh(symbol, tf, i);
            swingBar    = i;
            break;
         }
      }
      else if(direction < 0)
      {
         bool isConfirmed = ICT_IsConfirmedSwingLow(symbol, tf, i, swingLeft, swingRight);
         bool isVReversal = (!isConfirmed && sweepBarIndex > 0 &&
                             i >= impulseBar + 2 && i <= sweepBarIndex + 4 &&
                             ICT_IsPreImpulseOpposingSwing(symbol, tf, i, impulseBar, swingLeft, swingRight, false));
         if(isConfirmed || isVReversal)
         {
            brokenLevel = iLow(symbol, tf, i);
            swingBar    = i;
            break;
         }
      }
   }

   if(swingBar < 0 || brokenLevel <= 0.0)
      return(false);

   // Require a CLOSED candle between impulseBar and bar [1] to close strictly beyond the MSS swing
   bool brokeWithClose = false;
   for(int b = impulseBar; b >= 1; b--)
   {
      double cl = iClose(symbol, tf, b);
      if(direction > 0 && cl > brokenLevel) { brokeWithClose = true; break; }
      if(direction < 0 && cl < brokenLevel) { brokeWithClose = true; break; }
   }

   if(!brokeWithClose)
      return(false);

   // Verify the swing wasn't already broken BEFORE the 3-candle FVG sequence began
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
//| Evaluates closed HTF (H1/H4) swings, BOS, and liquidity reclaims |
//+------------------------------------------------------------------+
int ICT_EvaluateHTFStructureBias(const string symbol, const ENUM_TIMEFRAMES htf)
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
      if(sh2 <= 0.0 && ICT_IsConfirmedSwingHigh(symbol, htf, i, 2, 1))
      {
         if(sh1 <= 0.0) { sh1 = iHigh(symbol, htf, i); sh1Bar = i; }
         else           { sh2 = iHigh(symbol, htf, i); }
      }
      if(sl2 <= 0.0 && ICT_IsConfirmedSwingLow(symbol, htf, i, 2, 1))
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

   // 1. Active closed HTF Break of Structure
   if(c1 > sh1) return(1);
   if(c1 < sl1) return(-1);

   // 2. Fresh HTF ERL Liquidity Sweep + Rejection Reclaim (Turtle Soup reversal into IRL)
   if((l1 < sl1 || l2 < sl1) && c1 > sl1 && c1 > o1) return(1);
   if((h1 > sh1 || h2 > sh1) && c1 < sh1 && c1 < o1) return(-1);

   // 3. Confirmed HTF Swing Order Flow (HH+HL vs LH+LL)
   if(sh2 > 0.0 && sl2 > 0.0)
   {
      if(sh1 > sh2 && sl1 >= sl2) return(1);
      if(sl1 < sl2 && sh1 <= sh2) return(-1);
   }

   // 4. Most recent HTF impulse leg direction
   if(sl1Bar > 0 && sh1Bar > 0)
   {
      // If swing low formed more recently than swing high and held, price is expanding upward from SSL
      if(sl1Bar < sh1Bar && c1 >= (sh1 + sl1) * 0.5) return(1);
      if(sh1Bar < sl1Bar && c1 <= (sh1 + sl1) * 0.5) return(-1);
   }

   double mid = (sh1 + sl1) * 0.5;
   return((c1 > mid) ? 1 : ((c1 < mid) ? -1 : 99));
}

//+------------------------------------------------------------------+
//| Auto-Detect Correlated SMT Sibling Symbol (Preserves Suffixes)   |
//| EURUSDm <-> GBPUSDm                                              |
//+------------------------------------------------------------------+
string ICT_ResolveSMTSymbol(const string chartSymbol, const string customSMTSymbol)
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

   int posEU = StringFind(up, "EURUSD");
   if(posEU >= 0)
      cand = StringSubstr(chartSymbol, 0, posEU) + "GBPUSD" + StringSubstr(chartSymbol, posEU + 6);
   else
   {
      int posGU = StringFind(up, "GBPUSD");
      if(posGU >= 0)
         cand = StringSubstr(chartSymbol, 0, posGU) + "EURUSD" + StringSubstr(chartSymbol, posGU + 6);
   }

   if(StringLen(cand) > 0 && SymbolInfoInteger(cand, SYMBOL_EXIST))
      return(cand);

   return("");
}

//+------------------------------------------------------------------+
//| Check Cross-Pair SMT Divergence at Sweep Timestamp               |
//| Bullish SMT: Primary swept SSL (Lower Low) while sibling held HL |
//| Bearish SMT: Primary swept BSL (Higher High) while sibling held LH|
//+------------------------------------------------------------------+
bool ICT_CheckSMTDivergence(const string primarySym, const string smtSym,
                            const ENUM_TIMEFRAMES tf, const int direction,
                            const SICT_SweepEvent &sweep)
{
   if(StringLen(smtSym) == 0 || !sweep.valid || sweep.sweepBarIndex < 1)
      return(false);
   if(Bars(smtSym, tf) < 50)
      return(false);

   // Locate reference bar where primary formed the swept extreme prior to the sweep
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
//| Retest-Close Market Fill Dealing-Range Guard                     |
//| FVG & retest wick already tapped Discount/Premium (<=50%); allow |
//| confirmation rejection candle close up to 70% of dealing range.  |
//+------------------------------------------------------------------+
bool ICT_CheckRetestDealingRange(const int direction, const double fillPrice,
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
bool ICT_HasBlockingMajorBarrier(const int direction, const double entryPrice,
                                 const double slDist, const double minBarrierRR,
                                 const SICT_LiquidityPool &pools[], string &outBarrierLabel)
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

//+------------------------------------------------------------------+
//| Check if Any Unswept Opposing Draw on Liquidity Exists >= minDist|
//+------------------------------------------------------------------+
bool ICT_HasUnsweptOpposingDOL(const int direction, const double entryPrice,
                               const double minDistPrice, const SICT_LiquidityPool &pools[])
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
//| Find Nearest UNSWEPT Opposing Liquidity Target within [minRR,max]|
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
      if(pools[i].isSwept)
         continue; // Never target already-raided liquidity pools!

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
