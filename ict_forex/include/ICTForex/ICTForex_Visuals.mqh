//+------------------------------------------------------------------+
//|                                                  ICTForex_Visuals.mqh |
//|     Lightweight Non-Cluttering Chart Drawings for ICT Setups     |
//|        (Automatically skipped during Strategy Tester Optimization)|
//+------------------------------------------------------------------+
#ifndef __ICT_VISUALS_MQH__
#define __ICT_VISUALS_MQH__

#include <ICTForex\ICTForex_Structure.mqh>

void ICT_DrawSetupVisuals(const string prefix, const SICT_Setup &setup,
                          const datetime extendToTime, const bool enabled)
{
   if(!enabled || MQLInfoInteger(MQL_OPTIMIZATION))
      return;

   string id = prefix + "_" + IntegerToString((long)setup.setupTime);

   // 1. Draw Fair Value Gap Rectangle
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
         ObjectSetInteger(0, fvgName, OBJPROP_WIDTH, 1);
         ObjectSetInteger(0, fvgName, OBJPROP_SELECTABLE, false);
      }

      // Draw 50% Consequent Encroachment dashed line
      string ceName = id + "_CE";
      if(ObjectFind(0, ceName) < 0)
      {
         ObjectCreate(0, ceName, OBJ_TREND, 0, setup.fvg.thirdBarTime, setup.fvg.cePrice, extendToTime, setup.fvg.cePrice);
         ObjectSetInteger(0, ceName, OBJPROP_COLOR, clrGold);
         ObjectSetInteger(0, ceName, OBJPROP_STYLE, STYLE_DOT);
         ObjectSetInteger(0, ceName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, ceName, OBJPROP_SELECTABLE, false);
      }
   }

   // 2. Draw MSS Horizontal Break Line
   if(setup.mssLevel > 0.0)
   {
      string mssName = id + "_MSS";
      color  mssClr  = (setup.direction > 0) ? clrDodgerBlue : clrOrangeRed;
      if(ObjectFind(0, mssName) < 0)
      {
         ObjectCreate(0, mssName, OBJ_TREND, 0, setup.fvg.thirdBarTime, setup.mssLevel, extendToTime, setup.mssLevel);
         ObjectSetInteger(0, mssName, OBJPROP_COLOR, mssClr);
         ObjectSetInteger(0, mssName, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, mssName, OBJPROP_WIDTH, 1);
         ObjectSetInteger(0, mssName, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, mssName, OBJPROP_SELECTABLE, false);
      }
   }

   // 3. Draw Swept Liquidity Level Line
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

void ICT_CleanupVisuals(const string prefix)
{
   if(MQLInfoInteger(MQL_OPTIMIZATION))
      return;
   ObjectsDeleteAll(0, prefix + "_");
}

#endif // __ICT_VISUALS_MQH__
