//+------------------------------------------------------------------+
//|                                                    BotBridge.mqh |
//|   Shared MT5 <-> Dashboard Control, Heartbeat & Learning Logger  |
//|   Zero DLLs | Atomic FILE_COMMON I/O | Zero-Overhead in Tester   |
//+------------------------------------------------------------------+
#ifndef __BOT_BRIDGE_MQH__
#define __BOT_BRIDGE_MQH__

#define BRIDGE_ROOT_DIR        "trading_bridge"
#define BRIDGE_CONTROL_FILE    "trading_bridge\\control_state.txt"
#define BRIDGE_HEARTBEATS_DIR  "trading_bridge\\heartbeats"
#define BRIDGE_EVENTS_DIR      "trading_bridge\\events"
#define BRIDGE_COMMANDS_DIR    "trading_bridge\\commands"
#define BRIDGE_ACKS_DIR        "trading_bridge\\acks"
#define BRIDGE_STATE_FILE      "trading_bridge\\state.json"
#define BRIDGE_STATE_TMP       "trading_bridge\\state.json.tmp"
#define BRIDGE_HISTORY_FILE    "trading_bridge\\history.json"
#define BRIDGE_HISTORY_TMP     "trading_bridge\\history.json.tmp"
#define BRIDGE_MFEMAE_FILE     "trading_bridge\\mfe_mae.csv"

#define BRIDGE_GV_PAUSE_ALL    "BOT_PAUSE_ALL"
#define BRIDGE_GV_PREFIX       "BOT_PAUSE_"
#define BRIDGE_GV_CONTROL_SYNC "BOT_CTRL_SYNCED"

//+------------------------------------------------------------------+
//| Helper: True when running live/demo (false in Strategy Tester)   |
//+------------------------------------------------------------------+
bool BotBridge_IsLiveRuntime()
{
   return(!MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_OPTIMIZATION));
}

//+------------------------------------------------------------------+
//| Helper: Escape arbitrary text for safe JSON string values        |
//+------------------------------------------------------------------+
string BotBridge_JsonEscape(const string raw)
{
   string s = raw;
   StringReplace(s, "\\", "\\\\");
   StringReplace(s, "\"", "\\\"");
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   StringReplace(s, "\t", " ");
   return(s);
}

//+------------------------------------------------------------------+
//| Helper: Clean filename token (alphanumeric + underscore only)    |
//+------------------------------------------------------------------+
string BotBridge_CleanToken(const string raw)
{
   string out = "";
   int n = StringLen(raw);
   for(int i = 0; i < n; i++)
   {
      ushort ch = StringGetCharacter(raw, i);
      bool ok = ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
                 (ch >= '0' && ch <= '9') || ch == '_');
      out += ok ? ShortToString(ch) : "_";
   }
   return(out);
}

//+------------------------------------------------------------------+
//| Helper: Format datetime as ISO-8601 UTC/Server string            |
//+------------------------------------------------------------------+
string BotBridge_IsoTime(const datetime t)
{
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return(StringFormat("%04d-%02d-%02dT%02d:%02d:%02dZ",
                       dt.year, dt.mon, dt.day, dt.hour, dt.min, dt.sec));
}

//+------------------------------------------------------------------+
//| Helper: Current UTC date tag YYYYMMDD for daily JSONL rotation   |
//+------------------------------------------------------------------+
string BotBridge_DateTag(const datetime t)
{
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return(StringFormat("%04d%02d%02d", dt.year, dt.mon, dt.day));
}

//+------------------------------------------------------------------+
//| Load persisted pause flags from control_state.txt into GVs once  |
//+------------------------------------------------------------------+
void BotBridge_SyncControlFromDisk(const bool force = false)
{
   if(!BotBridge_IsLiveRuntime()) return;
   if(!force && GlobalVariableCheck(BRIDGE_GV_CONTROL_SYNC)) return;

   if(FileIsExist(BRIDGE_CONTROL_FILE, FILE_COMMON))
   {
      int fh = FileOpen(BRIDGE_CONTROL_FILE, FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(fh != INVALID_HANDLE)
      {
         while(!FileIsEnding(fh))
         {
            string line = FileReadString(fh);
            StringReplace(line, "\r", "");
            StringTrimLeft(line);
            StringTrimRight(line);
            if(StringLen(line) < 3 || StringSubstr(line, 0, 1) == "#") continue;

            int eq = StringFind(line, "=");
            if(eq <= 0) continue;
            string k = StringSubstr(line, 0, eq);
            string v = StringSubstr(line, eq + 1);
            double dv = StringToDouble(v);

            if(k == "GLOBAL_PAUSE")
               GlobalVariableSet(BRIDGE_GV_PAUSE_ALL, (dv > 0.5) ? 1.0 : 0.0);
            else if(StringFind(k, "MAGIC_") == 0)
            {
               string magicStr = StringSubstr(k, 6);
               if(StringLen(magicStr) > 0)
                  GlobalVariableSet(BRIDGE_GV_PREFIX + magicStr, (dv > 0.5) ? 1.0 : 0.0);
            }
         }
         FileClose(fh);
      }
   }
   GlobalVariableSet(BRIDGE_GV_CONTROL_SYNC, (double)TimeGMT());
}

//+------------------------------------------------------------------+
//| Check if this EA (by Magic) or ALL EAs are paused by Dashboard   |
//+------------------------------------------------------------------+
bool BotBridge_IsPaused(const ulong magic)
{
   if(!BotBridge_IsLiveRuntime()) return(false);

   // Lazy sync once per MT5 startup so pause survives terminal restarts
   if(!GlobalVariableCheck(BRIDGE_GV_CONTROL_SYNC))
      BotBridge_SyncControlFromDisk(false);

   if(GlobalVariableCheck(BRIDGE_GV_PAUSE_ALL) && GlobalVariableGet(BRIDGE_GV_PAUSE_ALL) > 0.5)
      return(true);

   string gvName = BRIDGE_GV_PREFIX + IntegerToString((long)magic);
   if(GlobalVariableCheck(gvName) && GlobalVariableGet(gvName) > 0.5)
      return(true);

   return(false);
}

//+------------------------------------------------------------------+
//| Set pause state for a specific magic (or magic=0 for GLOBAL)     |
//+------------------------------------------------------------------+
void BotBridge_SetPaused(const ulong magic, const bool paused)
{
   if(!BotBridge_IsLiveRuntime()) return;
   if(magic == 0)
      GlobalVariableSet(BRIDGE_GV_PAUSE_ALL, paused ? 1.0 : 0.0);
   else
      GlobalVariableSet(BRIDGE_GV_PREFIX + IntegerToString((long)magic), paused ? 1.0 : 0.0);
   GlobalVariableSet(BRIDGE_GV_CONTROL_SYNC, (double)TimeGMT());
}

//+------------------------------------------------------------------+
//| Map known magic numbers to canonical EA names                    |
//+------------------------------------------------------------------+
string BotBridge_StrategyNameByMagic(const ulong magic)
{
   if(magic == 610200)  return("ICT_Forex_SilverBullet_EA");
   if(magic == 620200)  return("ICT_Forex_2022_EA");
   if(magic == 630200)  return("ICT_Futures_SilverBullet_EA");
   if(magic == 640200)  return("ICT_Futures_2022_EA");
   if(magic == 2050200) return("MA_20_50_200_EA");
   if(magic == 515200)  return("MTF_TrendPullback_EA");
   if(magic == 710100)  return("SessionRangeBreakout_EA");
   if(magic == 720200)  return("DonchianTurtle_EA");
   if(magic == 730300)  return("BollingerRSI_MeanRev_EA");
   if(magic == 900001)  return("Dashboard_Manual");
   if(magic == 0)       return("Manual_MT5");
   return("EA_" + IntegerToString((long)magic));
}

//+------------------------------------------------------------------+
//| Append one structured JSONL event for dashboard & ML learning    |
//| Non-blocking, daily-rotated in Common\Files\trading_bridge\events|
//+------------------------------------------------------------------+
void BotBridge_LogEvent(const string eventType,
                        const ulong magic,
                        const string eaName,
                        const string symbol,
                        const ENUM_TIMEFRAMES tf,
                        const string direction,
                        const string reason,
                        const string extraJson = "{}")
{
   if(!BotBridge_IsLiveRuntime()) return;

   datetime nowUtc = TimeGMT();
   datetime nowSrv = TimeCurrent();
   string path = BRIDGE_EVENTS_DIR + "\\events_" + BotBridge_DateTag(nowUtc) + ".jsonl";

   int fh = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(fh == INVALID_HANDLE) return;

   FileSeek(fh, 0, SEEK_END);

   string ex = extraJson;
   StringTrimLeft(ex);
   StringTrimRight(ex);
   if(StringLen(ex) < 2 || StringSubstr(ex, 0, 1) != "{")
      ex = "{}";

   string line = StringFormat(
      "{\"ts_utc\":\"%s\",\"ts_server\":\"%s\",\"event\":\"%s\",\"magic\":%I64u,\"ea\":\"%s\","
      "\"symbol\":\"%s\",\"tf\":\"%s\",\"direction\":\"%s\",\"reason\":\"%s\",\"data\":%s}\n",
      BotBridge_IsoTime(nowUtc),
      BotBridge_IsoTime(nowSrv),
      BotBridge_JsonEscape(eventType),
      magic,
      BotBridge_JsonEscape(eaName),
      BotBridge_JsonEscape(symbol),
      EnumToString(tf),
      BotBridge_JsonEscape(direction),
      BotBridge_JsonEscape(reason),
      ex
   );

   FileWriteString(fh, line);
   FileClose(fh);
}

//+------------------------------------------------------------------+
//| Throttled skip/block logger (avoids repeating same reason/bar)   |
//+------------------------------------------------------------------+
void BotBridge_LogSkipOncePerBar(const ulong magic,
                                 const string eaName,
                                 const string symbol,
                                 const ENUM_TIMEFRAMES tf,
                                 const string reasonCode,
                                 const string detail,
                                 const string extraJson = "{}")
{
   if(!BotBridge_IsLiveRuntime()) return;

   static datetime s_lastBar = 0;
   static string   s_lastKey = "";
   datetime curBar = iTime(symbol, tf, 0);
   string key = IntegerToString((long)magic) + "|" + symbol + "|" + reasonCode;

   if(curBar == s_lastBar && key == s_lastKey)
      return;

   s_lastBar = curBar;
   s_lastKey = key;

   BotBridge_LogEvent("SETUP_SKIPPED", magic, eaName, symbol, tf, "NONE",
                      reasonCode + (StringLen(detail) > 0 ? (": " + detail) : ""),
                      extraJson);
}

//+------------------------------------------------------------------+
//| Log trade entry with exact requested vs filled slippage metrics  |
//+------------------------------------------------------------------+
void BotBridge_LogTradeOpen(const ulong magic,
                            const string eaName,
                            const string symbol,
                            const ENUM_TIMEFRAMES tf,
                            const ulong ticket,
                            const string direction,
                            const double lots,
                            const double reqPrice,
                            const double fillPrice,
                            const double sl,
                            const double tp,
                            const double spreadPips,
                            const double atr,
                            const string contextLabel)
{
   if(!BotBridge_IsLiveRuntime()) return;

   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double pt  = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double pip = (digits == 3 || digits == 5) ? pt * 10.0 : pt;
   double slipPips = 0.0;
   if(reqPrice > 0.0 && fillPrice > 0.0 && pip > 0.0)
   {
      // Positive slippage = worse fill than requested
      double rawDiff = (direction == "BUY" || direction == "BUY_LIMIT" || direction == "BUY_STOP")
                       ? (fillPrice - reqPrice)
                       : (reqPrice - fillPrice);
      slipPips = rawDiff / pip;
   }

   double slDist = (sl > 0.0 && fillPrice > 0.0) ? MathAbs(fillPrice - sl) : 0.0;
   double tpDist = (tp > 0.0 && fillPrice > 0.0) ? MathAbs(tp - fillPrice) : 0.0;
   double plannedRR = (slDist > 0.0 && tpDist > 0.0) ? (tpDist / slDist) : 0.0;

   string extra = StringFormat(
      "{\"ticket\":%I64u,\"lots\":%.2f,\"req_price\":%.*f,\"fill_price\":%.*f,\"sl\":%.*f,\"tp\":%.*f,"
      "\"slippage_pips\":%.2f,\"spread_pips\":%.2f,\"atr\":%.*f,\"planned_rr\":%.2f,\"context\":\"%s\"}",
      ticket, lots,
      digits, reqPrice, digits, fillPrice, digits, sl, digits, tp,
      slipPips, spreadPips, digits, atr, plannedRR,
      BotBridge_JsonEscape(contextLabel)
   );

   BotBridge_LogEvent("TRADE_OPENED", magic, eaName, symbol, tf, direction, contextLabel, extra);
}

//+------------------------------------------------------------------+
//| Atomic per-EA heartbeat file (throttled every 15s or state flip) |
//+------------------------------------------------------------------+
void BotBridge_Heartbeat(const ulong magic,
                         const string eaName,
                         const string symbol,
                         const ENUM_TIMEFRAMES tf,
                         const string status,
                         const string detail,
                         const double spreadPips = 0.0,
                         const double atr = 0.0,
                         const bool force = false)
{
   if(!BotBridge_IsLiveRuntime()) return;

   static datetime s_lastBeat = 0;
   static string   s_lastStatus = "";
   datetime nowUtc = TimeGMT();

   if(!force && status == s_lastStatus && (nowUtc - s_lastBeat) < 15)
      return;

   s_lastBeat   = nowUtc;
   s_lastStatus = status;

   string baseName = StringFormat("%s\\hb_%I64u_%s",
                                  BRIDGE_HEARTBEATS_DIR, magic, BotBridge_CleanToken(symbol));
   string tmpPath  = baseName + ".tmp";
   string dstPath  = baseName + ".json";

   int fh = FileOpen(tmpPath, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(fh == INVALID_HANDLE) return;

   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   bool paused = BotBridge_IsPaused(magic);

   string json = StringFormat(
      "{\"ts_utc\":\"%s\",\"ts_epoch\":%I64d,\"magic\":%I64u,\"ea\":\"%s\",\"symbol\":\"%s\","
      "\"tf\":\"%s\",\"status\":\"%s\",\"paused\":%s,\"detail\":\"%s\","
      "\"spread_pips\":%.2f,\"atr\":%.*f,\"account\":%I64d}\n",
      BotBridge_IsoTime(nowUtc),
      (long)nowUtc,
      magic,
      BotBridge_JsonEscape(eaName),
      BotBridge_JsonEscape(symbol),
      EnumToString(tf),
      BotBridge_JsonEscape(paused ? "PAUSED" : status),
      paused ? "true" : "false",
      BotBridge_JsonEscape(detail),
      spreadPips,
      digits, atr,
      AccountInfoInteger(ACCOUNT_LOGIN)
   );

   FileWriteString(fh, json);
   FileClose(fh);
   FileMove(tmpPath, FILE_COMMON, dstPath, FILE_COMMON | FILE_REWRITE);
}

#endif // __BOT_BRIDGE_MQH__
