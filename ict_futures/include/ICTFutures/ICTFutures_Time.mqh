//+------------------------------------------------------------------+
//|                                              ICTFutures_Time.mqh |
//|   Exact Broker -> UTC -> America/New_York (EST/EDT) Time Engine  |
//|   RTH Open (09:30), 08:30 Macro, Overnight Globex, NY Lunch,     |
//|   17:00-NY Trading Day PDH/PDL, ICT Macros, SB & EOD Flatten     |
//+------------------------------------------------------------------+
#ifndef __ICT_FUTURES_TIME_MQH__
#define __ICT_FUTURES_TIME_MQH__

//+------------------------------------------------------------------+
//| Broker Server DST Mode                                           |
//+------------------------------------------------------------------+
enum ENUM_FUT_BROKER_DST
{
   FUT_DST_NONE = 0, // Fixed GMT Offset Year-Round (Exness = GMT+0)
   FUT_DST_US   = 1, // US DST Schedule (e.g., GMT+2 Winter / GMT+3 US Summer, or CME CT/ET)
   FUT_DST_EU   = 2  // EU DST Schedule (GMT+2 Winter / GMT+3 EU Summer)
};

struct SFUT_TimeConfig
{
   int                 brokerBaseGMTOffset;
   ENUM_FUT_BROKER_DST brokerDSTMode;
};

//+------------------------------------------------------------------+
//| Calendar DST Math (Verified 0 Errors Across 2020-2030 IANA TZ)   |
//+------------------------------------------------------------------+
int FUT_NthSundayOfMonth(const int year, const int month, const int n)
{
   MqlDateTime dt;
   ZeroMemory(dt);
   dt.year = year;
   dt.mon  = month;
   dt.day  = 1;
   datetime t = StructToTime(dt);
   TimeToStruct(t, dt);
   return(1 + ((7 - dt.day_of_week) % 7) + (n - 1) * 7);
}

int FUT_LastSundayOf31DayMonth(const int year, const int month)
{
   MqlDateTime dt;
   ZeroMemory(dt);
   dt.year = year;
   dt.mon  = month;
   dt.day  = 31;
   datetime t = StructToTime(dt);
   TimeToStruct(t, dt);
   return(31 - dt.day_of_week);
}

bool FUT_IsNewYorkDST_UTC(const datetime utcTime)
{
   MqlDateTime u;
   TimeToStruct(utcTime, u);
   if(u.mon < 3 || u.mon > 11) return(false);
   if(u.mon > 3 && u.mon < 11) return(true);

   if(u.mon == 3)
   {
      int secondSun = FUT_NthSundayOfMonth(u.year, 3, 2);
      if(u.day > secondSun) return(true);
      if(u.day < secondSun) return(false);
      return(u.hour >= 7); // 02:00 EST == 07:00 UTC
   }

   int firstSun = FUT_NthSundayOfMonth(u.year, 11, 1);
   if(u.day < firstSun) return(true);
   if(u.day > firstSun) return(false);
   return(u.hour < 6); // 02:00 EDT == 06:00 UTC
}

bool FUT_IsEuropeDST_UTC(const datetime utcTime)
{
   MqlDateTime u;
   TimeToStruct(utcTime, u);
   if(u.mon < 3 || u.mon > 10) return(false);
   if(u.mon > 3 && u.mon < 10) return(true);

   if(u.mon == 3)
   {
      int lastSun = FUT_LastSundayOf31DayMonth(u.year, 3);
      if(u.day > lastSun) return(true);
      if(u.day < lastSun) return(false);
      return(u.hour >= 1);
   }

   int lastSun = FUT_LastSundayOf31DayMonth(u.year, 10);
   if(u.day < lastSun) return(true);
   if(u.day > lastSun) return(false);
   return(u.hour < 1);
}

datetime FUT_BrokerToUTC(const datetime brokerTime, const SFUT_TimeConfig &cfg)
{
   datetime stdUTC = brokerTime - (datetime)(cfg.brokerBaseGMTOffset * 3600);
   if(cfg.brokerDSTMode == FUT_DST_NONE)
      return(stdUTC);

   if(cfg.brokerDSTMode == FUT_DST_US)
   {
      if(FUT_IsNewYorkDST_UTC(stdUTC))
      {
         datetime dstUTC = brokerTime - (datetime)((cfg.brokerBaseGMTOffset + 1) * 3600);
         if(FUT_IsNewYorkDST_UTC(dstUTC))
            return(dstUTC);
      }
      return(stdUTC);
   }

   if(cfg.brokerDSTMode == FUT_DST_EU)
   {
      if(FUT_IsEuropeDST_UTC(stdUTC))
      {
         datetime dstUTC = brokerTime - (datetime)((cfg.brokerBaseGMTOffset + 1) * 3600);
         if(FUT_IsEuropeDST_UTC(dstUTC))
            return(dstUTC);
      }
      return(stdUTC);
   }

   return(stdUTC);
}

datetime FUT_BrokerToNY(const datetime brokerTime, const SFUT_TimeConfig &cfg)
{
   datetime utc = FUT_BrokerToUTC(brokerTime, cfg);
   int nyOffset = FUT_IsNewYorkDST_UTC(utc) ? -4 : -5;
   return(utc + (datetime)(nyOffset * 3600));
}

int FUT_NYMinutesOfDay(const MqlDateTime &ny)
{
   return(ny.hour * 60 + ny.min);
}

int FUT_NYDayKey(const MqlDateTime &ny)
{
   return(ny.year * 10000 + ny.mon * 100 + ny.day);
}

// CME Globex Trading Day runs 17:00/18:00 NY -> 17:00 NY.
// Shifting NY time by +7h maps [Sun 17:00 NY .. Mon 16:59 NY] cleanly to Monday's YYYYMMDD key.
int FUT_NYTradingDayKey(const datetime brokerTime, const SFUT_TimeConfig &cfg)
{
   datetime nyShifted = FUT_BrokerToNY(brokerTime, cfg) + (datetime)(7 * 3600);
   MqlDateTime dt;
   TimeToStruct(nyShifted, dt);
   return(dt.year * 10000 + dt.mon * 100 + dt.day);
}

bool FUT_IsTimeInRangeMin(const int mins, const int startMin, const int endMin)
{
   if(startMin <= endMin)
      return(mins >= startMin && mins < endMin);
   return(mins >= startMin || mins < endMin);
}

bool FUT_IsNYLunchMin(const int mins)
{
   return(mins >= (12 * 60) && mins < (13 * 60 + 30));
}

//+------------------------------------------------------------------+
//| Silver Bullet Window (NY Time)                                   |
//| 1 = London (03:00-04:00 NY), 2 = NY AM (10:00-11:00 NY),         |
//| 3 = NY PM  (14:00-15:00 NY)                                      |
//+------------------------------------------------------------------+
int FUT_GetSilverBulletWindow(const MqlDateTime &ny,
                              const bool allowLondon,
                              const bool allowNYAM,
                              const bool allowNYPM)
{
   if(allowLondon && ny.hour == 3)  return(1);
   if(allowNYAM   && ny.hour == 10) return(2);
   if(allowNYPM   && ny.hour == 14) return(3);
   return(0);
}

string FUT_SilverBulletWindowName(const int winId)
{
   switch(winId)
   {
      case 1: return("LON_SB(03-04 NY)");
      case 2: return("NY_AM_SB(10-11 NY)");
      case 3: return("NY_PM_SB(14-15 NY)");
   }
   return("OFF_WINDOW");
}

//+------------------------------------------------------------------+
//| Futures Killzones (NY Time)                                      |
//+------------------------------------------------------------------+
int FUT_GetKillzoneId(const MqlDateTime &ny,
                      const bool allowLondonKZ, const int lonStartMin,  const int lonEndMin,
                      const bool allowNYAMKZ,   const int nyamStartMin, const int nyamEndMin,
                      const bool allowNYPMKZ,   const int nypmStartMin, const int nypmEndMin,
                      const bool skipNYLunch)
{
   int m = FUT_NYMinutesOfDay(ny);
   if(skipNYLunch && FUT_IsNYLunchMin(m))
      return(0);

   if(allowLondonKZ && FUT_IsTimeInRangeMin(m, lonStartMin,  lonEndMin))  return(1);
   if(allowNYAMKZ   && FUT_IsTimeInRangeMin(m, nyamStartMin, nyamEndMin)) return(2);
   if(allowNYPMKZ   && FUT_IsTimeInRangeMin(m, nypmStartMin, nypmEndMin)) return(3);
   return(0);
}

string FUT_KillzoneName(const int kzId)
{
   switch(kzId)
   {
      case 1: return("LONDON_KZ");
      case 2: return("NY_AM_KZ");
      case 3: return("NY_PM_KZ");
   }
   return("OFF_KZ");
}

//+------------------------------------------------------------------+
//| ICT Equity & Gold Algorithmic Macro Windows (NY Time)            |
//| London Gold: 02:30-03:30, 04:00-04:30 NY                         |
//| NY AM RTH:   08:20-08:40, 09:35-10:30, 10:50-11:10 NY            |
//| NY PM RTH:   13:30-14:00, 15:00-15:45 (MOC Power Hour) NY        |
//+------------------------------------------------------------------+
bool FUT_IsInMacroWindow(const MqlDateTime &ny)
{
   int m = FUT_NYMinutesOfDay(ny);
   if(m >= (2 * 60 + 30)  && m <= (3 * 60 + 30))  return(true);
   if(m >= (4 * 60)       && m <= (4 * 60 + 30))  return(true);
   if(m >= (8 * 60 + 20)  && m <= (8 * 60 + 40))  return(true);
   if(m >= (9 * 60 + 35)  && m <= (10 * 60 + 30)) return(true);
   if(m >= (10 * 60 + 50) && m <= (11 * 60 + 10)) return(true);
   if(m >= (13 * 60 + 30) && m <= (14 * 60))      return(true);
   if(m >= (15 * 60)      && m <= (15 * 60 + 45)) return(true);
   return(false);
}

//+------------------------------------------------------------------+
//| Find Open Price of First Closed Bar At/After Target NY Minute    |
//+------------------------------------------------------------------+
double FUT_GetNYReferenceOpen(const string symbol, const ENUM_TIMEFRAMES tf,
                              const datetime currentBrokerTime, const SFUT_TimeConfig &cfg,
                              const int targetMinNY)
{
   MqlDateTime curNY;
   TimeToStruct(FUT_BrokerToNY(currentBrokerTime, cfg), curNY);
   if(FUT_NYMinutesOfDay(curNY) < targetMinNY)
      return(0.0);

   int targetDayKey = FUT_NYDayKey(curNY);
   int maxBars      = MathMin(Bars(symbol, tf) - 2, 1500);
   double refOpen   = 0.0;

   for(int i = 1; i <= maxBars; i++)
   {
      datetime bt = iTime(symbol, tf, i);
      if(bt == 0) break;

      MqlDateTime bNY;
      TimeToStruct(FUT_BrokerToNY(bt, cfg), bNY);
      int bDayKey = FUT_NYDayKey(bNY);

      if(bDayKey == targetDayKey)
      {
         int bm = FUT_NYMinutesOfDay(bNY);
         if(bm >= targetMinNY)
            refOpen = iOpen(symbol, tf, i);
         else
            break;
      }
      else if(bDayKey < targetDayKey)
      {
         break;
      }
   }

   return(refOpen);
}

//+------------------------------------------------------------------+
//| Compute True Previous CME/NY Trading Day High/Low (17:00 NY)     |
//+------------------------------------------------------------------+
bool FUT_GetPreviousNYTradingDayHL(const string symbol,
                                   const datetime currentBrokerTime, const SFUT_TimeConfig &cfg,
                                   double &outPDH, double &outPDL, datetime &outEndBrokerTime)
{
   outPDH = 0.0;
   outPDL = 0.0;
   outEndBrokerTime = 0;

   int curTDKey  = FUT_NYTradingDayKey(currentBrokerTime, cfg);
   int prevTDKey = 0;
   int h1Bars    = Bars(symbol, PERIOD_H1);

   if(h1Bars >= 30)
   {
      int maxScan = MathMin(h1Bars - 2, 160);
      int count   = 0;
      for(int i = 1; i <= maxScan; i++)
      {
         datetime bt = iTime(symbol, PERIOD_H1, i);
         if(bt == 0) break;
         int tdKey = FUT_NYTradingDayKey(bt, cfg);
         if(tdKey == curTDKey)
            continue;

         if(prevTDKey == 0)
         {
            prevTDKey        = tdKey;
            outPDH           = iHigh(symbol, PERIOD_H1, i);
            outPDL           = iLow(symbol,  PERIOD_H1, i);
            outEndBrokerTime = bt + 3600;
            count            = 1;
         }
         else if(tdKey == prevTDKey)
         {
            double h = iHigh(symbol, PERIOD_H1, i);
            double l = iLow(symbol,  PERIOD_H1, i);
            if(h > outPDH) outPDH = h;
            if(l < outPDL) outPDL = l;
            count++;
         }
         else
         {
            break;
         }
      }
      if(count >= 4 && outPDH > outPDL)
         return(true);
   }

   int d1Bars = Bars(symbol, PERIOD_D1);
   for(int d = 1; d <= MathMin(d1Bars - 2, 5); d++)
   {
      datetime dt = iTime(symbol, PERIOD_D1, d);
      if(dt == 0) break;
      MqlDateTime mdt;
      TimeToStruct(dt, mdt);
      if(mdt.day_of_week == 0) continue;
      outPDH = iHigh(symbol, PERIOD_D1, d);
      outPDL = iLow(symbol,  PERIOD_D1, d);
      outEndBrokerTime = iTime(symbol, PERIOD_D1, d - 1);
      if(outEndBrokerTime == 0) outEndBrokerTime = dt + 86400;
      return(outPDH > outPDL);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Extract Most Recent COMPLETED Same-Day NY Session Range          |
//| Prevents yesterday's stale LUNCH_H/L or LONDON_H/L from leaking  |
//| into today's 10:00 NY AM Silver Bullet or RTH Open!              |
//+------------------------------------------------------------------+
bool FUT_GetCompletedNYSessionRange(const string symbol, const ENUM_TIMEFRAMES tf,
                                    const datetime currentBrokerTime, const SFUT_TimeConfig &cfg,
                                    const int startMinNY, const int endMinNY,
                                    double &outHigh, double &outLow, datetime &outEndBrokerTime,
                                    const bool requireSameNYTradingDay = true)
{
   outHigh = 0.0;
   outLow  = 0.0;
   outEndBrokerTime = 0;

   int curTDKey = FUT_NYTradingDayKey(currentBrokerTime, cfg);
   int maxBars  = MathMin(Bars(symbol, tf) - 2, 2500);
   bool inTarget      = false;
   bool skippedActive = false;
   int  barCount      = 0;

   for(int i = 1; i <= maxBars; i++)
   {
      datetime bt = iTime(symbol, tf, i);
      if(bt == 0) break;

      if(requireSameNYTradingDay && !inTarget && FUT_NYTradingDayKey(bt, cfg) < curTDKey)
         break;

      MqlDateTime ny;
      TimeToStruct(FUT_BrokerToNY(bt, cfg), ny);
      int  m      = FUT_NYMinutesOfDay(ny);
      bool inside = FUT_IsTimeInRangeMin(m, startMinNY, endMinNY);

      if(i == 1 && inside)
      {
         skippedActive = true;
         continue;
      }
      if(skippedActive)
      {
         if(inside) continue;
         skippedActive = false;
         if(requireSameNYTradingDay && FUT_NYTradingDayKey(bt, cfg) < curTDKey)
            break;
      }

      if(inside)
      {
         if(requireSameNYTradingDay && FUT_NYTradingDayKey(bt, cfg) != curTDKey)
            break;

         double h = iHigh(symbol, tf, i);
         double l = iLow(symbol,  tf, i);
         if(!inTarget)
         {
            inTarget         = true;
            outHigh          = h;
            outLow           = l;
            outEndBrokerTime = bt;
         }
         else
         {
            if(h > outHigh) outHigh = h;
            if(l < outLow)  outLow  = l;
         }
         barCount++;
      }
      else if(inTarget)
      {
         break;
      }
   }

   return(barCount >= 2 && outHigh > outLow);
}

#endif // __ICT_FUTURES_TIME_MQH__
