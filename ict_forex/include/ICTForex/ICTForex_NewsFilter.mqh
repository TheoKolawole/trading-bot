//+------------------------------------------------------------------+
//|                                          ICTForex_NewsFilter.mqh |
//|   Native MT5 Economic Calendar High-Impact News Blackout v1.20   |
//|   Smart 2-Tier Filtering (Ignores Crude Oil/Auctions on FX,      |
//|   Full Window for Tier-1 CPI/NFP/FOMC/Rates, Tight for Tier-2)   |
//+------------------------------------------------------------------+
#ifndef __ICT_NEWS_FILTER_MQH__
#define __ICT_NEWS_FILTER_MQH__

#define ICT_NEWS_CSV_FILE "mt5_high_impact_news.csv"

struct SICT_NewsEvent
{
   datetime eventTime;    // Broker server time
   string   currency;     // 3-letter ISO currency (USD, EUR, GBP, JPY, ...)
   int      importance;   // 2 = Medium, 3 = High
   int      minsBefore;   // Event-specific pre-release blackout minutes
   int      minsAfter;    // Event-specific post-release blackout minutes
   string   title;
};

class CICT_NewsFilter
{
private:
   bool           m_enabled;
   int            m_minsBefore;
   int            m_minsAfter;
   bool           m_includeMedium;
   bool           m_smartTiering;
   bool           m_isEnergySymbol;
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

      string symU = symbol;
      StringToUpper(symU);
      m_isEnergySymbol = (StringFind(symU, "OIL") >= 0 || StringFind(symU, "WTI") >= 0 ||
                          StringFind(symU, "BRENT") >= 0 || StringFind(symU, "XTI") >= 0 ||
                          StringFind(symU, "XBR") >= 0 || StringFind(symU, "NGAS") >= 0 ||
                          StringFind(symU, "CL") == 0);

      if(StringLen(customCSV) > 0)
      {
         string parts[];
         int cnt = StringSplit(customCSV, ',', parts);
         for(int i = 0; i < cnt; i++)
            AddCurrencyUnique(parts[i]);
         if(ArraySize(m_currencies) > 0)
            return;
      }

      string base   = SymbolInfoString(symbol, SYMBOL_CURRENCY_BASE);
      string profit = SymbolInfoString(symbol, SYMBOL_CURRENCY_PROFIT);
      AddCurrencyUnique(base);
      AddCurrencyUnique(profit);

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

   // Compute per-event blackout window; returns false if event is irrelevant noise
   bool ClassifyEventWindow(const string title, const int imp, int &outBefore, int &outAfter) const
   {
      if(!m_smartTiering)
      {
         outBefore = m_minsBefore;
         outAfter  = m_minsAfter;
         return(true);
      }

      string u = title;
      StringToUpper(u);

      // 1. Exclude Energy inventory & Treasury auction calendar clutter on non-energy symbols
      //    (Fixes EIA Crude Oil @ 10:30 NY wiping out 75% of every Wednesday NY AM Silver Bullet!)
      if(!m_isEnergySymbol)
      {
         if(StringFind(u, "CRUDE OIL") >= 0 || StringFind(u, "NATURAL GAS") >= 0 ||
            StringFind(u, "CUSHING") >= 0   || StringFind(u, "GASOLINE") >= 0 ||
            StringFind(u, "BAKER HUGHES") >= 0)
            return(false);
      }
      if(StringFind(u, "NOTE AUCTION") >= 0 || StringFind(u, "BOND AUCTION") >= 0 ||
         StringFind(u, "BILL AUCTION") >= 0 || StringFind(u, "TIPS AUCTION") >= 0 ||
         StringFind(u, "WASDE") >= 0)
         return(false);

      // 2. Routine Central Bank Speeches (79x/yr Lagarde, 35x/yr Bailey):
      //    Keep full blackout ONLY for rate-decision Press Conferences or Fed Chair Powell;
      //    otherwise skip routine speeches so whole London/NY sessions aren't paralyzed.
      if(StringFind(u, "SPEECH") >= 0 || StringFind(u, "SPEAKS") >= 0)
      {
         if(StringFind(u, "POWELL") >= 0 || StringFind(u, "PRESS CONFERENCE") >= 0)
         {
            outBefore = MathMin(m_minsBefore, 15);
            outAfter  = m_minsAfter;
            return(true);
         }
         return(false);
      }

      // 3. Tier-1 Macro Releases: Full blackout [m_minsBefore, m_minsAfter]
      bool isTier1 = (
         (StringFind(u, "CPI") >= 0 && StringFind(u, "EXPECTATIONS") < 0) ||
         StringFind(u, "CONSUMER PRICE INDEX") >= 0 ||
         (StringFind(u, "NONFARM") >= 0 && StringFind(u, "ADP") < 0) ||
         StringFind(u, "UNEMPLOYMENT RATE") >= 0 ||
         StringFind(u, "INTEREST RATE DECISION") >= 0 ||
         StringFind(u, "MONETARY POLICY STATEMENT") >= 0 ||
         StringFind(u, "PRESS CONFERENCE") >= 0 ||
         StringFind(u, "FOMC") >= 0 ||
         StringFind(u, "POWELL") >= 0 ||
         StringFind(u, "PCE PRICE") >= 0 ||
         StringFind(u, "CORE PCE") >= 0 ||
         StringFind(u, "GDP") >= 0 ||
         StringFind(u, "RETAIL SALES") >= 0 ||
         StringFind(u, "PPI") >= 0 ||
         StringFind(u, "ISM MANUFACTURING PMI") >= 0 ||
         StringFind(u, "ISM NON-MANUFACTURING PMI") >= 0 ||
         StringFind(u, "ISM SERVICES PMI") >= 0
      );

      if(isTier1 && imp >= 3)
      {
         outBefore = m_minsBefore;
         outAfter  = m_minsAfter;
         return(true);
      }

      // 4. Tier-2 High/Medium Releases (Jobless Claims, ADP, JOLTS, Home Sales, Durable Goods):
      //    Tight [-10m, +5m] blackout protects against release-second spread spikes without killing the hour
      outBefore = MathMin(m_minsBefore, 10);
      outAfter  = MathMin(m_minsAfter,  5);
      return(outBefore > 0 || outAfter > 0);
   }

   void SortEventsByTime()
   {
      int n = ArraySize(m_events);
      if(n <= 1) return;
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

   void ExportHistoryCSVIfStale()
   {
      if(m_isTester || m_csvExported) return;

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
               return;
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
         if(imp < 2) continue;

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

         int evBefore = m_minsBefore, evAfter = m_minsAfter;
         if(!ClassifyEventWindow(cols[3], imp, evBefore, evAfter))
            continue;

         if(count >= cap)
         {
            cap *= 2;
            ArrayResize(m_events, cap);
         }
         m_events[count].eventTime  = (datetime)StringToInteger(cols[0]);
         m_events[count].currency   = cols[1];
         m_events[count].importance = imp;
         m_events[count].minsBefore = evBefore;
         m_events[count].minsAfter  = evAfter;
         m_events[count].title      = cols[3];
         count++;
      }
      FileClose(fh);
      ArrayResize(m_events, count);
      SortEventsByTime();
      PrintFormat("[NEWS CACHE] Loaded %d filtered historical news events (SmartTier=%d) for Strategy Tester.",
                  count, (int)m_smartTiering);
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

         int evBefore = m_minsBefore, evAfter = m_minsAfter;
         if(!ClassifyEventWindow(ev.name, imp, evBefore, evAfter))
            continue;

         m_events[count].eventTime  = vals[i].time;
         m_events[count].currency   = country.currency;
         m_events[count].importance = imp;
         m_events[count].minsBefore = evBefore;
         m_events[count].minsAfter  = evAfter;
         m_events[count].title      = ev.name;
         count++;
      }

      ArrayResize(m_events, count);
      SortEventsByTime();
   }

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
      m_enabled        = false;
      m_minsBefore     = 30;
      m_minsAfter      = 15;
      m_includeMedium  = false;
      m_smartTiering   = true;
      m_isEnergySymbol = false;
      m_lastRefresh    = 0;
      m_isTester       = false;
      m_testerWarned   = false;
      m_csvExported    = false;
   }

   void Init(const string symbol, const bool enabled,
             const int minsBefore, const int minsAfter,
             const bool includeMedium, const string customCurrenciesCSV,
             const bool smartTiering = true)
   {
      m_enabled       = enabled;
      m_minsBefore    = MathMax(0, minsBefore);
      m_minsAfter     = MathMax(0, minsAfter);
      m_includeMedium = includeMedium;
      m_smartTiering  = smartTiering;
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

   // Variable-window O(log N) check: properly handles overlapping Tier-1 and Tier-2 events
   bool IsNewsBlackout(const datetime currentTime, string &outActiveEvent)
   {
      outActiveEvent = "";
      if(!m_enabled) return(false);

      if(!m_isTester && (TimeLocal() - m_lastRefresh >= 900))
         RefreshLiveCalendar();

      int n = ArraySize(m_events);
      if(n == 0) return(false);

      datetime maxWindowStart = currentTime - (datetime)(m_minsAfter * 60);
      datetime maxWindowEnd   = currentTime + (datetime)(m_minsBefore * 60);

      int idx = LowerBound(maxWindowStart);
      for(int k = idx; k < n && m_events[k].eventTime <= maxWindowEnd; k++)
      {
         datetime evStart = m_events[k].eventTime - (datetime)(m_events[k].minsBefore * 60);
         datetime evEnd   = m_events[k].eventTime + (datetime)(m_events[k].minsAfter  * 60);
         if(currentTime >= evStart && currentTime <= evEnd)
         {
            int diffMin = (int)((m_events[k].eventTime - currentTime) / 60);
            string rel = (diffMin >= 0) ? StringFormat("in %dm", diffMin) : StringFormat("%dm ago", -diffMin);
            outActiveEvent = StringFormat("%s %s (%s)", m_events[k].currency, m_events[k].title, rel);
            return(true);
         }
      }
      return(false);
   }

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
