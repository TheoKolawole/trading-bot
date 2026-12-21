//+------------------------------------------------------------------+
//|                                               ICTForex_NewsFilter.mqh |
//|     Native MT5 Economic Calendar High-Impact News Blackout       |
//|    Live/Demo: CalendarValueHistory() + Auto FILE_COMMON Export   |
//|    Strategy Tester: O(log N) Binary Search over Shared CSV Cache |
//+------------------------------------------------------------------+
#ifndef __ICT_NEWS_FILTER_MQH__
#define __ICT_NEWS_FILTER_MQH__

#define ICT_NEWS_CSV_FILE "mt5_high_impact_news.csv"

struct SICT_NewsEvent
{
   datetime eventTime;    // Broker server time
   string   currency;     // 3-letter ISO currency (USD, EUR, GBP, JPY, ...)
   int      importance;   // 2 = Medium, 3 = High
   string   title;
};

class CICT_NewsFilter
{
private:
   bool           m_enabled;
   int            m_minsBefore;
   int            m_minsAfter;
   bool           m_includeMedium;
   string         m_currencies[];
   SICT_NewsEvent m_events[];
   datetime       m_lastRefresh;
   bool           m_isTester;
   bool           m_testerWarned;
   bool           m_csvExported;

   void AddCurrencyUnique(const string raw)
   {
      string c = raw;
      StringTrimLeft(c);
      StringTrimRight(c);
      StringToUpper(c);
      if(StringLen(c) != 3) return;

      // Skip non-fiat metal/crypto base codes
      if(c == "XAU" || c == "XAG" || c == "XPT" || c == "XPD" || c == "BTC" || c == "ETH")
         return;

      int n = ArraySize(m_currencies);
      for(int i = 0; i < n; i++)
         if(m_currencies[i] == c) return;

      ArrayResize(m_currencies, n + 1);
      m_currencies[n] = c;
   }

   void ParseCurrencies(const string symbol, const string customCSV)
   {
      ArrayResize(m_currencies, 0);

      if(StringLen(customCSV) > 0)
      {
         string parts[];
         int cnt = StringSplit(customCSV, ',', parts);
         for(int i = 0; i < cnt; i++)
            AddCurrencyUnique(parts[i]);
         if(ArraySize(m_currencies) > 0)
            return;
      }

      // Auto-detect from MT5 symbol metadata
      string base   = SymbolInfoString(symbol, SYMBOL_CURRENCY_BASE);
      string profit = SymbolInfoString(symbol, SYMBOL_CURRENCY_PROFIT);
      AddCurrencyUnique(base);
      AddCurrencyUnique(profit);

      // Fallback symbol-name heuristics for Index/Commodity CFDs & Futures
      string symU = symbol;
      StringToUpper(symU);
      if(StringFind(symU, "USTEC") >= 0 || StringFind(symU, "US500") >= 0 ||
         StringFind(symU, "US30")  >= 0 || StringFind(symU, "NAS100") >= 0 ||
         StringFind(symU, "SPX")   >= 0 || StringFind(symU, "USOIL") >= 0 ||
         StringFind(symU, "XAU")   >= 0 || StringFind(symU, "XAG")   >= 0 ||
         StringFind(symU, "NQ")    == 0 || StringFind(symU, "MNQ")   == 0 ||
         StringFind(symU, "ES")    == 0 || StringFind(symU, "MES")   == 0 ||
         StringFind(symU, "YM")    == 0 || StringFind(symU, "GC")    == 0)
      {
         AddCurrencyUnique("USD");
      }
      if(StringFind(symU, "DE40") >= 0 || StringFind(symU, "DAX") >= 0)
         AddCurrencyUnique("EUR");
      if(StringFind(symU, "UK100") >= 0 || StringFind(symU, "FTSE") >= 0)
         AddCurrencyUnique("GBP");
      if(StringFind(symU, "JP225") >= 0)
         AddCurrencyUnique("JPY");

      if(ArraySize(m_currencies) == 0)
         AddCurrencyUnique("USD");
   }

   bool MatchesCurrency(const string cur) const
   {
      int n = ArraySize(m_currencies);
      for(int i = 0; i < n; i++)
         if(m_currencies[i] == cur) return(true);
      return(false);
   }

   int MapImportance(const ENUM_CALENDAR_EVENT_IMPORTANCE imp) const
   {
      if(imp == CALENDAR_IMPORTANCE_HIGH)     return(3);
      if(imp == CALENDAR_IMPORTANCE_MODERATE) return(2);
      return(1);
   }

   void SortEventsByTime()
   {
      int n = ArraySize(m_events);
      if(n <= 1) return;
      // Shell sort: O(N log N) worst-case, zero recursion, fast on nearly-sorted arrays
      for(int gap = n >> 1; gap > 0; gap >>= 1)
      {
         for(int i = gap; i < n; i++)
         {
            SICT_NewsEvent key = m_events[i];
            int j = i;
            while(j >= gap && m_events[j - gap].eventTime > key.eventTime)
            {
               m_events[j] = m_events[j - gap];
               j -= gap;
            }
            m_events[j] = key;
         }
      }
   }

   // Export multi-year MT5 native calendar into FILE_COMMON once per 24h for Strategy Tester use
   void ExportHistoryCSVIfStale()
   {
      if(m_isTester || m_csvExported) return;

      // Check existing file age & non-empty size
      if(FileIsExist(ICT_NEWS_CSV_FILE, FILE_COMMON))
      {
         int rh = FileOpen(ICT_NEWS_CSV_FILE, FILE_READ | FILE_TXT | FILE_COMMON);
         if(rh != INVALID_HANDLE)
         {
            datetime mtime = (datetime)FileGetInteger(rh, FILE_MODIFY_DATE);
            ulong    fsize = FileSize(rh);
            FileClose(rh);
            if(fsize > 64 && TimeLocal() - mtime < 86400)
            {
               m_csvExported = true;
               return; // Fresh (<24h)
            }
         }
      }

      MqlCalendarValue vals[];
      datetime fromT = D'2020.01.01 00:00:00';
      datetime toT   = TimeCurrent() + 14 * 86400;
      if(CalendarValueHistory(vals, fromT, toT) <= 0)
         return;

      int fh = FileOpen(ICT_NEWS_CSV_FILE, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE)
         return;

      int exported = 0;
      int total = ArraySize(vals);
      for(int i = 0; i < total; i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev)) continue;
         int imp = MapImportance(ev.importance);
         if(imp < 2) continue; // Only Medium (2) & High (3)

         MqlCalendarCountry country;
         if(!CalendarCountryById(ev.country_id, country)) continue;

         string title = ev.name;
         StringReplace(title, ";", ",");
         StringReplace(title, "\r", " ");
         StringReplace(title, "\n", " ");

         FileWriteString(fh, StringFormat("%I64d;%s;%d;%s\n", (long)vals[i].time, country.currency, imp, title));
         exported++;
      }
      FileClose(fh);
      if(exported > 0)
      {
         m_csvExported = true;
         PrintFormat("[NEWS CACHE] Exported %d Medium/High calendar events to Common\\Files\\%s for Strategy Tester.",
                     exported, ICT_NEWS_CSV_FILE);
      }
   }

   void LoadFromCommonCSV()
   {
      ArrayResize(m_events, 0);
      if(!FileIsExist(ICT_NEWS_CSV_FILE, FILE_COMMON))
      {
         if(!m_testerWarned)
         {
            m_testerWarned = true;
            PrintFormat("[NEWS INFO] Strategy Tester cache Common\\Files\\%s not found yet. "
                        "Attach any ICT EA once to a live Demo chart to auto-export MT5 calendar history.",
                        ICT_NEWS_CSV_FILE);
         }
         return;
      }

      int fh = FileOpen(ICT_NEWS_CSV_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE) return;

      int minImp = m_includeMedium ? 2 : 3;
      int count  = 0;
      int cap    = 256;
      ArrayResize(m_events, cap);

      while(!FileIsEnding(fh))
      {
         string line = FileReadString(fh);
         StringReplace(line, "\r", "");
         if(StringLen(line) < 8) continue;

         string cols[];
         if(StringSplit(line, ';', cols) < 4) continue;

         int imp = (int)StringToInteger(cols[2]);
         if(imp < minImp) continue;
         if(!MatchesCurrency(cols[1])) continue;

         if(count >= cap)
         {
            cap *= 2;
            ArrayResize(m_events, cap);
         }
         m_events[count].eventTime  = (datetime)StringToInteger(cols[0]);
         m_events[count].currency   = cols[1];
         m_events[count].importance = imp;
         m_events[count].title      = cols[3];
         count++;
      }
      FileClose(fh);
      ArrayResize(m_events, count);
      SortEventsByTime();
      PrintFormat("[NEWS CACHE] Loaded %d filtered historical news events for Strategy Tester.", count);
   }

   void RefreshLiveCalendar()
   {
      m_lastRefresh = TimeLocal();
      if(!m_csvExported)
         ExportHistoryCSVIfStale();

      ArrayResize(m_events, 0);
      MqlCalendarValue vals[];
      datetime now   = TimeCurrent();
      datetime fromT = now - (datetime)(MathMax(m_minsAfter, 60) * 60) - 3600;
      datetime toT   = now + 48 * 3600;

      if(CalendarValueHistory(vals, fromT, toT) <= 0)
         return;

      int minImp = m_includeMedium ? 2 : 3;
      int total  = ArraySize(vals);
      int count  = 0;
      ArrayResize(m_events, total);

      for(int i = 0; i < total; i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev)) continue;
         int imp = MapImportance(ev.importance);
         if(imp < minImp) continue;

         MqlCalendarCountry country;
         if(!CalendarCountryById(ev.country_id, country)) continue;
         if(!MatchesCurrency(country.currency)) continue;

         m_events[count].eventTime  = vals[i].time;
         m_events[count].currency   = country.currency;
         m_events[count].importance = imp;
         m_events[count].title      = ev.name;
         count++;
      }

      ArrayResize(m_events, count);
      SortEventsByTime();
   }

   // Binary search: first index with eventTime >= targetTime
   int LowerBound(const datetime targetTime) const
   {
      int lo = 0, hi = ArraySize(m_events);
      while(lo < hi)
      {
         int mid = (lo + hi) >> 1;
         if(m_events[mid].eventTime < targetTime) lo = mid + 1;
         else hi = mid;
      }
      return(lo);
   }

public:
   CICT_NewsFilter()
   {
      m_enabled       = false;
      m_minsBefore    = 30;
      m_minsAfter     = 15;
      m_includeMedium = false;
      m_lastRefresh   = 0;
      m_isTester      = false;
      m_testerWarned  = false;
      m_csvExported   = false;
   }

   void Init(const string symbol, const bool enabled,
             const int minsBefore, const int minsAfter,
             const bool includeMedium, const string customCurrenciesCSV)
   {
      m_enabled       = enabled;
      m_minsBefore    = MathMax(0, minsBefore);
      m_minsAfter     = MathMax(0, minsAfter);
      m_includeMedium = includeMedium;
      m_isTester      = (bool)MQLInfoInteger(MQL_TESTER);
      m_lastRefresh   = 0;
      m_testerWarned  = false;
      m_csvExported   = false;

      ParseCurrencies(symbol, customCurrenciesCSV);

      if(!m_enabled) return;

      if(m_isTester)
      {
         LoadFromCommonCSV();
      }
      else
      {
         ExportHistoryCSVIfStale();
         RefreshLiveCalendar();
      }
   }

   // Returns true if currentTime is inside [event - minsBefore, event + minsAfter]
   bool IsNewsBlackout(const datetime currentTime, string &outActiveEvent)
   {
      outActiveEvent = "";
      if(!m_enabled) return(false);

      // Refresh live calendar every 15 minutes
      if(!m_isTester && (TimeLocal() - m_lastRefresh >= 900))
         RefreshLiveCalendar();

      int n = ArraySize(m_events);
      if(n == 0) return(false);

      datetime windowStart = currentTime - (datetime)(m_minsAfter * 60);
      datetime windowEnd   = currentTime + (datetime)(m_minsBefore * 60);

      int idx = LowerBound(windowStart);
      if(idx < n && m_events[idx].eventTime <= windowEnd)
      {
         int diffMin = (int)((m_events[idx].eventTime - currentTime) / 60);
         string rel = (diffMin >= 0) ? StringFormat("in %dm", diffMin) : StringFormat("%dm ago", -diffMin);
         outActiveEvent = StringFormat("%s %s (%s)", m_events[idx].currency, m_events[idx].title, rel);
         return(true);
      }
      return(false);
   }

   // Compact HUD summary string ("CLEAR" / "NEXT: USD CPI in 42m" / "BLACKOUT: USD NFP (in 8m)")
   string GetHUDStatus(const datetime currentTime)
   {
      if(!m_enabled) return("OFF");

      string active = "";
      if(IsNewsBlackout(currentTime, active))
         return("BLACKOUT: " + StringSubstr(active, 0, 34));

      int n = ArraySize(m_events);
      if(n == 0)
         return(m_isTester ? "NO_CSV_CACHE" : "CLEAR");

      int idx = LowerBound(currentTime);
      if(idx < n)
      {
         long secLeft = (long)(m_events[idx].eventTime - currentTime);
         if(secLeft <= 24 * 3600)
         {
            int hrs  = (int)(secLeft / 3600);
            int mins = (int)((secLeft % 3600) / 60);
            string eta = (hrs > 0) ? StringFormat("%dh%02dm", hrs, mins) : StringFormat("%dm", mins);
            return(StringFormat("NEXT: %s %s (%s)",
                                m_events[idx].currency, StringSubstr(m_events[idx].title, 0, 22), eta));
         }
      }
      return("CLEAR");
   }
};

#endif // __ICT_NEWS_FILTER_MQH__
