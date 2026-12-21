//+------------------------------------------------------------------+
//|                                                ICTForex_Time.mqh |
//|     Exact Broker -> UTC -> America/New_York (EST/EDT) Time Engine|
//|   Silver Bullet Windows, ICT Killzones, ICT Macros, NY Midnight  |
//|       Open & True 17:00-NY Trading Day Session/PDH/PDL Logic     |
//+------------------------------------------------------------------+
#ifndef __ICT_TIME_MQH__
#define __ICT_TIME_MQH__

//+------------------------------------------------------------------+
//| Broker Server Daylight Saving Mode                               |
//+------------------------------------------------------------------+
enum ENUM_BROKER_DST_MODE
{
   BROKER_DST_NONE = 0, // Fixed GMT Offset Year-Round (e.g., Exness = GMT+0)
   BROKER_DST_US   = 1, // US DST Schedule (e.g., GMT+2 Winter / GMT+3 US Summer)
   BROKER_DST_EU   = 2  // EU DST Schedule (e.g., GMT+2 Winter / GMT+3 EU Summer)
};

//+------------------------------------------------------------------+
//| Time Configuration Struct                                        |
//+------------------------------------------------------------------+
struct SICT_TimeConfig
{
   int                  brokerBaseGMTOffset; // Winter/Standard GMT offset of broker server (Exness = 0)
   ENUM_BROKER_DST_MODE brokerDSTMode;       // Broker DST mode (Exness = BROKER_DST_NONE)
};

//+------------------------------------------------------------------+
//| Return day-of-month of Nth Sunday (n=1..5) for given year/month  |
//+------------------------------------------------------------------+
int ICT_NthSundayOfMonth(const int year, const int month, const int n)
{
   MqlDateTime dt;
   ZeroMemory(dt);
   dt.year = year;
   dt.mon  = month;
   dt.day  = 1;
   datetime t = StructToTime(dt);
   TimeToStruct(t, dt); // dt.day_of_week: 0=Sun, 1=Mon, ..., 6=Sat

   int offsetToFirstSun = (7 - dt.day_of_week) % 7;
   return(1 + offsetToFirstSun + (n - 1) * 7);
}

//+------------------------------------------------------------------+
//| Return day-of-month of Last Sunday for 31-day months (Mar / Oct) |
//+------------------------------------------------------------------+
int ICT_LastSundayOf31DayMonth(const int year, const int month)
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

//+------------------------------------------------------------------+
//| Check whether a UTC timestamp falls inside US Eastern DST (EDT)  |
//| Rule (2007+): 2nd Sun of Mar 07:00 UTC .. 1st Sun of Nov 06:00 UTC|
//+------------------------------------------------------------------+
bool ICT_IsNewYorkDST_UTC(const datetime utcTime)
{
   MqlDateTime u;
   TimeToStruct(utcTime, u);

   if(u.mon < 3 || u.mon > 11) return(false);
   if(u.mon > 3 && u.mon < 11) return(true);

   if(u.mon == 3)
   {
      int secondSun = ICT_NthSundayOfMonth(u.year, 3, 2);
      if(u.day > secondSun) return(true);
      if(u.day < secondSun) return(false);
      return(u.hour >= 7); // 02:00 EST == 07:00 UTC
   }

   // November
   int firstSun = ICT_NthSundayOfMonth(u.year, 11, 1);
   if(u.day < firstSun) return(true);
   if(u.day > firstSun) return(false);
   return(u.hour < 6); // 02:00 EDT == 06:00 UTC
}

//+------------------------------------------------------------------+
//| Check whether a UTC timestamp falls inside EU DST                |
//| Rule: Last Sun of Mar 01:00 UTC .. Last Sun of Oct 01:00 UTC     |
//+------------------------------------------------------------------+
bool ICT_IsEuropeDST_UTC(const datetime utcTime)
{
   MqlDateTime u;
   TimeToStruct(utcTime, u);

   if(u.mon < 3 || u.mon > 10) return(false);
   if(u.mon > 3 && u.mon < 10) return(true);

   if(u.mon == 3)
   {
      int lastSun = ICT_LastSundayOf31DayMonth(u.year, 3);
      if(u.day > lastSun) return(true);
      if(u.day < lastSun) return(false);
      return(u.hour >= 1);
   }

   // October
   int lastSun = ICT_LastSundayOf31DayMonth(u.year, 10);
   if(u.day < lastSun) return(true);
   if(u.day > lastSun) return(false);
   return(u.hour < 1);
}

//+------------------------------------------------------------------+
//| Convert Broker Server Time -> Exact UTC                          |
//+------------------------------------------------------------------+
datetime ICT_BrokerToUTC(const datetime brokerTime, const SICT_TimeConfig &cfg)
{
   datetime stdUTC = brokerTime - (datetime)(cfg.brokerBaseGMTOffset * 3600);

   if(cfg.brokerDSTMode == BROKER_DST_NONE)
      return(stdUTC);

   if(cfg.brokerDSTMode == BROKER_DST_US)
   {
      // Two-pass check handles the 1-hour DST spring-forward/fall-back boundary cleanly
      if(ICT_IsNewYorkDST_UTC(stdUTC))
      {
         datetime dstUTC = brokerTime - (datetime)((cfg.brokerBaseGMTOffset + 1) * 3600);
         if(ICT_IsNewYorkDST_UTC(dstUTC))
            return(dstUTC);
      }
      return(stdUTC);
   }

   if(cfg.brokerDSTMode == BROKER_DST_EU)
   {
      if(ICT_IsEuropeDST_UTC(stdUTC))
      {
         datetime dstUTC = brokerTime - (datetime)((cfg.brokerBaseGMTOffset + 1) * 3600);
         if(ICT_IsEuropeDST_UTC(dstUTC))
            return(dstUTC);
      }
      return(stdUTC);
   }

   return(stdUTC);
}

//+------------------------------------------------------------------+
//| Convert Broker Server Time -> Exact America/New_York Local Time  |
//+------------------------------------------------------------------+
datetime ICT_BrokerToNY(const datetime brokerTime, const SICT_TimeConfig &cfg)
{
   datetime utc = ICT_BrokerToUTC(brokerTime, cfg);
   int nyOffsetHours = ICT_IsNewYorkDST_UTC(utc) ? -4 : -5;
   return(utc + (datetime)(nyOffsetHours * 3600));
}

//+------------------------------------------------------------------+
//| Helpers on New York MqlDateTime & 17:00-NY Trading Day Key       |
//+------------------------------------------------------------------+
int ICT_NYMinutesOfDay(const MqlDateTime &ny)
{
   return(ny.hour * 60 + ny.min);
}

int ICT_NYDayKey(const MqlDateTime &ny)
{
   return(ny.year * 10000 + ny.mon * 100 + ny.day);
}

// Institutional Forex/CME Trading Day runs 17:00 NY -> 17:00 NY.
// Shifting NY time forward by +7 hours maps [Sun 17:00 NY .. Mon 16:59 NY] cleanly to Monday's YYYYMMDD key.
int ICT_NYTradingDayKey(const datetime brokerTime, const SICT_TimeConfig &cfg)
{
   datetime nyShifted = ICT_BrokerToNY(brokerTime, cfg) + (datetime)(7 * 3600);
   MqlDateTime dt;
   TimeToStruct(nyShifted, dt);
   return(dt.year * 10000 + dt.mon * 100 + dt.day);
}

bool ICT_IsTimeInRangeMin(const int mins, const int startMin, const int endMin)
{
   if(startMin <= endMin)
      return(mins >= startMin && mins < endMin);
   // Overnight wrap (e.g., Asian session 20:00 -> 00:00 or 20:00 -> 02:00)
   return(mins >= startMin || mins < endMin);
}

//+------------------------------------------------------------------+
//| Silver Bullet Window Identifier (America/New_York)               |
//| 1 = London Open (03:00-04:00 NY)                                 |
//| 2 = NY AM       (10:00-11:00 NY)                                 |
//| 3 = NY PM       (14:00-15:00 NY)                                 |
//| 0 = Outside enabled Silver Bullet windows                        |
//+------------------------------------------------------------------+
int ICT_GetSilverBulletWindow(const MqlDateTime &ny,
                              const bool allowLondon,
                              const bool allowNYAM,
                              const bool allowNYPM)
{
   if(allowLondon && ny.hour == 3)  return(1);
   if(allowNYAM   && ny.hour == 10) return(2);
   if(allowNYPM   && ny.hour == 14) return(3);
   return(0);
}

string ICT_SilverBulletWindowName(const int winId)
{
   switch(winId)
   {
      case 1: return("LONDON_SB(03-04 NY)");
      case 2: return("NY_AM_SB(10-11 NY)");
      case 3: return("NY_PM_SB(14-15 NY)");
   }
   return("OFF_WINDOW");
}

//+------------------------------------------------------------------+
//| ICT Killzone Identifier (America/New_York)                       |
//| 1 = London KZ  (default 02:00-05:00 NY)                          |
//| 2 = NY AM KZ   (default 07:00-11:00 NY)                          |
//| 3 = NY PM KZ   (default 13:30-16:00 NY)                          |
//| 0 = Outside enabled Killzones                                    |
//+------------------------------------------------------------------+
int ICT_GetKillzoneId(const MqlDateTime &ny,
                      const bool allowLondonKZ, const int lonStartMin, const int lonEndMin,
                      const bool allowNYAMKZ,   const int nyamStartMin, const int nyamEndMin,
                      const bool allowNYPMKZ,   const int nypmStartMin, const int nypmEndMin)
{
   int m = ICT_NYMinutesOfDay(ny);
   if(allowLondonKZ && ICT_IsTimeInRangeMin(m, lonStartMin, lonEndMin))   return(1);
   if(allowNYAMKZ   && ICT_IsTimeInRangeMin(m, nyamStartMin, nyamEndMin)) return(2);
   if(allowNYPMKZ   && ICT_IsTimeInRangeMin(m, nypmStartMin, nypmEndMin)) return(3);
   return(0);
}

string ICT_KillzoneName(const int kzId)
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
//| Authentic ICT Algorithmic Macro Windows (America/New_York)       |
//| London Macros: 02:33-03:00 & 04:03-04:30 NY                      |
//| NY AM Macros:  07:50-08:10, 08:50-09:10, 09:50-10:10, 10:50-11:10|
//| NY PM Macros:  13:10-13:40 & 15:15-15:45 NY                      |
//+------------------------------------------------------------------+
bool ICT_IsInMacroWindow(const MqlDateTime &ny)
{
   int m = ICT_NYMinutesOfDay(ny);
   // London Macros (+ Silver Bullet core overlap 03:00-03:30)
   if(m >= (2 * 60 + 30) && m <= (3 * 60 + 30)) return(true);
   if(m >= (4 * 60)      && m <= (4 * 60 + 30)) return(true);
   // NY AM Macros (xx:50 .. xx:10 around 08:00, 09:00, 10:00, 11:00)
   if(m >= (7 * 60 + 50)  && m <= (8 * 60 + 15))  return(true);
   if(m >= (8 * 60 + 50)  && m <= (9 * 60 + 15))  return(true);
   if(m >= (9 * 60 + 50)  && m <= (10 * 60 + 30)) return(true);
   if(m >= (10 * 60 + 50) && m <= (11 * 60 + 10)) return(true);
   // NY PM Macros
   if(m >= (13 * 60 + 10) && m <= (13 * 60 + 45)) return(true);
   if(m >= (15 * 60 + 10) && m <= (15 * 60 + 45)) return(true);
   return(false);
}

//+------------------------------------------------------------------+
//| Compute NY Midnight Open (00:00 NY) on the current NY day        |
//| Strictly scans closed bars only (zero lookahead)                 |
//+------------------------------------------------------------------+
double ICT_GetNYMidnightOpen(const string symbol, const ENUM_TIMEFRAMES tf,
                             const datetime currentBrokerTime, const SICT_TimeConfig &cfg)
{
   MqlDateTime curNY;
   TimeToStruct(ICT_BrokerToNY(currentBrokerTime, cfg), curNY);
   int targetDayKey = ICT_NYDayKey(curNY);

   int maxBars = MathMin(Bars(symbol, tf) - 2, 1500);
   double midnightOpen = 0.0;

   // Walk backwards from bar [1] while bars remain in targetDayKey; the oldest bar in targetDayKey is 00:00 NY open
   for(int i = 1; i <= maxBars; i++)
   {
      datetime bt = iTime(symbol, tf, i);
      if(bt == 0) break;

      MqlDateTime bNY;
      TimeToStruct(ICT_BrokerToNY(bt, cfg), bNY);
      int bDayKey = ICT_NYDayKey(bNY);

      if(bDayKey == targetDayKey)
      {
         midnightOpen = iOpen(symbol, tf, i);
      }
      else if(bDayKey < targetDayKey)
      {
         break;
      }
   }
   return(midnightOpen);
}

//+------------------------------------------------------------------+
//| Compute True Previous NY Trading Day High/Low (17:00 NY Close)   |
//| Eliminates GMT+0 Sunday D1 mini-bar corruption on Mondays        |
//+------------------------------------------------------------------+
bool ICT_GetPreviousNYTradingDayHL(const string symbol,
                                   const datetime currentBrokerTime, const SICT_TimeConfig &cfg,
                                   double &outPDH, double &outPDL, datetime &outEndBrokerTime)
{
   outPDH = 0.0;
   outPDL = 0.0;
   outEndBrokerTime = 0;

   int curTDKey  = ICT_NYTradingDayKey(currentBrokerTime, cfg);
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
         int tdKey = ICT_NYTradingDayKey(bt, cfg);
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

   // Fallback: PERIOD_D1 skipping Sunday mini-bars (day_of_week == 0)
   int d1Bars = Bars(symbol, PERIOD_D1);
   for(int d = 1; d <= MathMin(d1Bars - 2, 5); d++)
   {
      datetime dt = iTime(symbol, PERIOD_D1, d);
      if(dt == 0) break;
      MqlDateTime mdt;
      TimeToStruct(dt, mdt);
      if(mdt.day_of_week == 0) continue; // Skip GMT+0 Sunday candle
      outPDH = iHigh(symbol, PERIOD_D1, d);
      outPDL = iLow(symbol,  PERIOD_D1, d);
      outEndBrokerTime = iTime(symbol, PERIOD_D1, d - 1);
      if(outEndBrokerTime == 0) outEndBrokerTime = dt + 86400;
      return(outPDH > outPDL);
   }
   return(false);
}

//+------------------------------------------------------------------+
//| Extract Completed Session High/Low in NY Time (e.g., Asian 20-00)|
//| If requireSameNYTradingDay=true, rejects stale yesterday pools   |
//+------------------------------------------------------------------+
bool ICT_GetCompletedNYSessionRange(const string symbol, const ENUM_TIMEFRAMES tf,
                                    const datetime currentBrokerTime, const SICT_TimeConfig &cfg,
                                    const int startMinNY, const int endMinNY,
                                    double &outHigh, double &outLow, datetime &outEndBrokerTime,
                                    const bool requireSameNYTradingDay = true)
{
   outHigh = 0.0;
   outLow  = 0.0;
   outEndBrokerTime = 0;

   int curTDKey = ICT_NYTradingDayKey(currentBrokerTime, cfg);
   int maxBars  = MathMin(Bars(symbol, tf) - 2, 2000);
   bool inTargetSession = false;
   bool skippedActive   = false;
   int  barCount        = 0;

   for(int i = 1; i <= maxBars; i++)
   {
      datetime bt = iTime(symbol, tf, i);
      if(bt == 0) break;

      if(requireSameNYTradingDay && !inTargetSession && ICT_NYTradingDayKey(bt, cfg) < curTDKey)
         break;

      MqlDateTime ny;
      TimeToStruct(ICT_BrokerToNY(bt, cfg), ny);
      int m = ICT_NYMinutesOfDay(ny);
      bool inside = ICT_IsTimeInRangeMin(m, startMinNY, endMinNY);

      // If bar [1] is STILL inside the session, skip the incomplete active session
      if(i == 1 && inside)
      {
         skippedActive = true;
         continue;
      }

      if(skippedActive)
      {
         if(inside) continue;
         skippedActive = false;
         if(requireSameNYTradingDay && ICT_NYTradingDayKey(bt, cfg) < curTDKey)
            break;
      }

      if(inside)
      {
         if(requireSameNYTradingDay && ICT_NYTradingDayKey(bt, cfg) != curTDKey)
            break;

         double h = iHigh(symbol, tf, i);
         double l = iLow(symbol, tf, i);
         if(!inTargetSession)
         {
            inTargetSession  = true;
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
      else if(inTargetSession)
      {
         // We walked past the beginning of the completed session
         break;
      }
   }

   return(barCount >= 2 && outHigh > outLow);
}

#endif // __ICT_TIME_MQH__
