//+------------------------------------------------------------------+
//|                                                    BotBridge.mqh |
//|   Shared MT5 <-> Dashboard Control, Heartbeat & Learning Logger  |
//|   v2.00 | Zero DLLs | Atomic FILE_COMMON I/O | 0 Tester Overhead |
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
//| Helper: Format bool as JSON literal ("true" / "false")           |
//+------------------------------------------------------------------+
string BotBridge_JsonBool(const bool v)
{
   return(v ? "true" : "false");
}

//+------------------------------------------------------------------+
//| Helper: Ensure an extra JSON fragment is a valid JSON object     |
//+------------------------------------------------------------------+
string BotBridge_SanitizeJsonObj(const string raw)
{
   string ex = raw;
   StringTrimLeft(ex);
   StringTrimRight(ex);
   if(StringLen(ex) < 2 || StringSubstr(ex, 0, 1) != "{" || StringSubstr(ex, StringLen(ex) - 1, 1) != "}")
      return("{}");
   return(ex);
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
//| Helper: Format datetime as ISO-8601 UTC string (with Z)          |
//+------------------------------------------------------------------+
string BotBridge_IsoTime(const datetime t)
{
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return(StringFormat("%04d-%02d-%02dT%02d:%02d:%02dZ",
                       dt.year, dt.mon, dt.day, dt.hour, dt.min, dt.sec));
}

//+------------------------------------------------------------------+
//| Helper: Format broker server datetime as ISO-8601 local (no Z)   |
//+------------------------------------------------------------------+
string BotBridge_IsoLocal(const datetime t)
{
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return(StringFormat("%04d-%02d-%02dT%02d:%02d:%02d",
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
//| Helper: Smart Pip / Handle unit size for FX, Gold & Indices      |
//+------------------------------------------------------------------+
double BotBridge_PipSize(const string symbol)
{
   int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double pt     = SymbolInfoDouble(symbol, SYMBOL_POINT);
   if(digits == 3 || digits == 5) return(pt * 10.0);
   string up = symbol;
   StringToUpper(up);
   if(digits <= 2 && (StringFind(up, "USTEC") >= 0 || StringFind(up, "NAS") >= 0 ||
                      StringFind(up, "US500") >= 0 || StringFind(up, "SPX") >= 0 ||
                      StringFind(up, "US30")  >= 0 || StringFind(up, "XAU") >= 0 ||
                      StringFind(up, "GOLD")  >= 0 || StringFind(up, "DAX") >= 0 ||
                      StringFind(up, "GER")   >= 0))
      return(1.0);
   return((pt > 0.0) ? pt : 0.0001);
}

//+------------------------------------------------------------------+
//| Helper: Human-readable MT5 OnDeinit reason code                  |
//+------------------------------------------------------------------+
string BotBridge_DeinitReasonText(const int reason)
{
   switch(reason)
   {
      case REASON_PROGRAM:     return("PROGRAM (0)");
      case REASON_REMOVE:      return("REMOVE (1)");
      case REASON_RECOMPILE:   return("RECOMPILE (2)");
      case REASON_CHARTCHANGE: return("CHARTCHANGE (3)");
      case REASON_CHARTCLOSE:  return("CHARTCLOSE (4)");
      case REASON_PARAMETERS:  return("PARAMETERS (5)");
      case REASON_ACCOUNT:     return("ACCOUNT (6)");
      case REASON_TEMPLATE:    return("TEMPLATE (7)");
      case REASON_INITFAILED:  return("INITFAILED (8)");
      case REASON_CLOSE:       return("TERMINAL_CLOSE (9)");
      default:                 return(StringFormat("UNKNOWN (%d)", reason));
   }
}

//+------------------------------------------------------------------+
//| Helper: Infer structured severity from canonical event type      |
//+------------------------------------------------------------------+
string BotBridge_InferSeverity(const string eventType)
{
   if(StringFind(eventType, "ERROR") >= 0 || StringFind(eventType, "REJECT") >= 0 || StringFind(eventType, "FAIL") >= 0)
      return("ERROR");
   if(StringFind(eventType, "RISK") >= 0 || StringFind(eventType, "FLATTEN") >= 0 || StringFind(eventType, "BLOCK") >= 0)
      return("RISK");
   if(StringFind(eventType, "TRADE_OPEN") >= 0 || StringFind(eventType, "TRADE_CLOSE") >= 0 ||
      StringFind(eventType, "DEAL_FILLED") >= 0 || StringFind(eventType, "ORDER_FILLED") >= 0 ||
      StringFind(eventType, "PARTIAL") >= 0)
      return("TRADE");
   if(StringFind(eventType, "BE_") >= 0 || StringFind(eventType, "TRAIL") >= 0 ||
      StringFind(eventType, "MODIF") >= 0 || StringFind(eventType, "EXIT") >= 0 ||
      StringFind(eventType, "PENDING_") >= 0 || StringFind(eventType, "PYRAMID") >= 0)
      return("MANAGE");
   if(StringFind(eventType, "SETUP_") >= 0 || StringFind(eventType, "BOX_") >= 0 || StringFind(eventType, "SIGNAL") >= 0)
      return("SIGNAL");
   if(StringFind(eventType, "PAUSE") >= 0 || StringFind(eventType, "WARN") >= 0)
      return("WARN");
   return("INFO");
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
   if(magic == 740400)  return("PortfolioMeanRev_EA");
   if(magic == 900001)  return("Dashboard_Manual");
   if(magic == 0)       return("Manual_MT5");
   return("EA_" + IntegerToString((long)magic));
}

//+------------------------------------------------------------------+
//| Append one structured JSONL event (with retry & rich metadata)   |
//| Non-blocking, daily-rotated in Common\Files\trading_bridge\events|
//+------------------------------------------------------------------+
void BotBridge_LogEventEx(const string severity,
                          const string eventType,
                          const ulong magic,
                          const string eaName,
                          const string symbol,
                          const ENUM_TIMEFRAMES tf,
                          const string direction,
                          const string reason,
                          const ulong ticket = 0,
                          const string extraJson = "{}")
{
   if(!BotBridge_IsLiveRuntime()) return;

   datetime nowUtc = TimeGMT();
   datetime nowSrv = TimeCurrent();
   string path = BRIDGE_EVENTS_DIR + "\\events_" + BotBridge_DateTag(nowUtc) + ".jsonl";

   int fh = INVALID_HANDLE;
   for(int attempt = 0; attempt < 5; attempt++)
   {
      fh = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(fh != INVALID_HANDLE) break;
      if(attempt == 0)
      {
         FolderCreate(BRIDGE_ROOT_DIR, FILE_COMMON);
         FolderCreate(BRIDGE_EVENTS_DIR, FILE_COMMON);
      }
      Sleep(5);
   }
   if(fh == INVALID_HANDLE) return;

   FileSeek(fh, 0, SEEK_END);

   string sev = (StringLen(severity) > 0) ? severity : BotBridge_InferSeverity(eventType);
   string ex  = BotBridge_SanitizeJsonObj(extraJson);

   string line = StringFormat(
      "{\"ts_utc\":\"%s\",\"ts_server\":\"%s\",\"severity\":\"%s\",\"event\":\"%s\",\"magic\":%I64u,"
      "\"ea\":\"%s\",\"symbol\":\"%s\",\"tf\":\"%s\",\"direction\":\"%s\",\"ticket\":%I64u,"
      "\"account\":%I64d,\"reason\":\"%s\",\"data\":%s}\n",
      BotBridge_IsoTime(nowUtc),
      BotBridge_IsoLocal(nowSrv),
      BotBridge_JsonEscape(sev),
      BotBridge_JsonEscape(eventType),
      magic,
      BotBridge_JsonEscape(eaName),
      BotBridge_JsonEscape(symbol),
      EnumToString(tf),
      BotBridge_JsonEscape(direction),
      ticket,
      AccountInfoInteger(ACCOUNT_LOGIN),
      BotBridge_JsonEscape(reason),
      ex
   );

   FileWriteString(fh, line);
   FileClose(fh);
}

//+------------------------------------------------------------------+
//| Backward-compatible wrapper around BotBridge_LogEventEx          |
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
   BotBridge_LogEventEx(BotBridge_InferSeverity(eventType), eventType, magic, eaName,
                        symbol, tf, direction, reason, 0, extraJson);
}

//+------------------------------------------------------------------+
//| Multi-key throttled skip logger (at most once per reason per bar)|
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
   static string   s_seenKeys[16];
   static int      s_seenCount = 0;

   datetime curBar = iTime(symbol, tf, 0);
   if(curBar != s_lastBar)
   {
      s_lastBar   = curBar;
      s_seenCount = 0;
   }

   string key = IntegerToString((long)magic) + "|" + symbol + "|" + reasonCode;
   for(int i = 0; i < s_seenCount; i++)
   {
      if(s_seenKeys[i] == key)
         return;
   }
   if(s_seenCount < 16)
      s_seenKeys[s_seenCount++] = key;

   string sev = "SIGNAL";
   if(reasonCode == "DAILY_LOSS_CAP" || reasonCode == "DAILY_PROFIT_LOCK" ||
      reasonCode == "CONSEC_LOSS_PAUSE" || reasonCode == "NEWS_BLACKOUT" ||
      reasonCode == "MARGIN_INSUFFICIENT" || reasonCode == "ALGO_DISABLED")
      sev = "RISK";

   BotBridge_LogEventEx(sev, "SETUP_SKIPPED", magic, eaName, symbol, tf, "NONE",
                        reasonCode + (StringLen(detail) > 0 ? (": " + detail) : ""),
                        0, extraJson);
}

//+------------------------------------------------------------------+
//| Log risk / circuit-breaker state (deduplicated once per bar)     |
//+------------------------------------------------------------------+
void BotBridge_LogRiskGuard(const ulong magic,
                            const string eaName,
                            const string symbol,
                            const ENUM_TIMEFRAMES tf,
                            const string guardCode,
                            const string detail,
                            const string extraJson = "{}")
{
   if(!BotBridge_IsLiveRuntime()) return;

   static datetime s_riskBar = 0;
   static string   s_riskKeys[8];
   static int      s_riskCount = 0;

   datetime curBar = iTime(symbol, tf, 0);
   if(curBar != s_riskBar)
   {
      s_riskBar   = curBar;
      s_riskCount = 0;
   }

   string key = IntegerToString((long)magic) + "|" + symbol + "|" + guardCode;
   for(int i = 0; i < s_riskCount; i++)
   {
      if(s_riskKeys[i] == key) return;
   }
   if(s_riskCount < 8)
      s_riskKeys[s_riskCount++] = key;

   string ex = StringFormat(
      "{\"guard\":\"%s\",\"balance\":%.2f,\"equity\":%.2f,\"floating_pnl\":%.2f,\"meta\":%s}",
      BotBridge_JsonEscape(guardCode),
      AccountInfoDouble(ACCOUNT_BALANCE),
      AccountInfoDouble(ACCOUNT_EQUITY),
      AccountInfoDouble(ACCOUNT_PROFIT),
      BotBridge_SanitizeJsonObj(extraJson)
   );

   BotBridge_LogEventEx("RISK", "RISK_CIRCUIT_BREAKER", magic, eaName, symbol, tf, "NONE",
                        guardCode + (StringLen(detail) > 0 ? (": " + detail) : ""),
                        0, ex);
}

//+------------------------------------------------------------------+
//| Log trade entry with slippage, risk sizing & feature snapshot    |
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
                            const string contextLabel,
                            const string featuresJson = "{}",
                            const double unitSizeOverride = 0.0)
{
   if(!BotBridge_IsLiveRuntime()) return;

   int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double pt     = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double unit   = (unitSizeOverride > 0.0) ? unitSizeOverride : BotBridge_PipSize(symbol);
   bool   isBuy  = (direction == "BUY" || direction == "BUY_LIMIT" || direction == "BUY_STOP");

   double slipPrice  = 0.0;
   double slipPoints = 0.0;
   double slipPips   = 0.0;
   if(reqPrice > 0.0 && fillPrice > 0.0)
   {
      // Positive slippage = worse fill than requested
      slipPrice  = isBuy ? (fillPrice - reqPrice) : (reqPrice - fillPrice);
      slipPoints = (pt > 0.0) ? (slipPrice / pt) : 0.0;
      slipPips   = (unit > 0.0) ? (slipPrice / unit) : 0.0;
   }

   double slDist    = (sl > 0.0 && fillPrice > 0.0) ? MathAbs(fillPrice - sl) : 0.0;
   double tpDist    = (tp > 0.0 && fillPrice > 0.0) ? MathAbs(tp - fillPrice) : 0.0;
   double plannedRR = (slDist > 0.0 && tpDist > 0.0) ? (tpDist / slDist) : 0.0;

   double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance   = AccountInfoDouble(ACCOUNT_BALANCE);
   double freeMgn   = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double tickSize  = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickVal   = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tickVal <= 0.0) tickVal = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_VALUE);

   double riskMoneyEst = (slDist > 0.0 && tickSize > 0.0 && tickVal > 0.0)
                         ? ((slDist / tickSize) * tickVal * lots) : 0.0;
   double riskPctEst   = (equity > 0.0 && riskMoneyEst > 0.0) ? ((riskMoneyEst / equity) * 100.0) : 0.0;

   bool isPending = (StringFind(direction, "LIMIT") >= 0 || StringFind(direction, "STOP") >= 0);

   string extra = StringFormat(
      "{\"ticket\":%I64u,\"order_kind\":\"%s\",\"lots\":%.2f,\"req_price\":%.*f,\"fill_price\":%.*f,"
      "\"sl\":%.*f,\"tp\":%.*f,\"sl_dist\":%.*f,\"tp_dist\":%.*f,\"sl_units\":%.2f,\"tp_units\":%.2f,"
      "\"slippage_price\":%.*f,\"slippage_points\":%.1f,\"slippage_pips\":%.2f,"
      "\"spread_pips\":%.2f,\"atr\":%.*f,\"planned_rr\":%.2f,"
      "\"risk_money_est\":%.2f,\"risk_pct_est\":%.2f,\"equity\":%.2f,\"balance\":%.2f,\"free_margin\":%.2f,"
      "\"context\":\"%s\",\"features\":%s}",
      ticket, (isPending ? "PENDING" : "MARKET"), lots,
      digits, reqPrice, digits, fillPrice, digits, sl, digits, tp,
      digits, slDist, digits, tpDist,
      (unit > 0.0 ? slDist / unit : 0.0), (unit > 0.0 ? tpDist / unit : 0.0),
      digits, slipPrice, slipPoints, slipPips,
      spreadPips, digits, atr, plannedRR,
      riskMoneyEst, riskPctEst, equity, balance, freeMgn,
      BotBridge_JsonEscape(contextLabel),
      BotBridge_SanitizeJsonObj(featuresJson)
   );

   BotBridge_LogEventEx("TRADE", "TRADE_OPENED", magic, eaName, symbol, tf, direction, contextLabel, ticket, extra);
}

//+------------------------------------------------------------------+
//| Log active trade management (BE, Trail, Partial TP, EA Exit)     |
//+------------------------------------------------------------------+
void BotBridge_LogTradeManage(const string eventType,
                              const ulong magic,
                              const string eaName,
                              const string symbol,
                              const ENUM_TIMEFRAMES tf,
                              const ulong ticket,
                              const string direction,
                              const string detail,
                              const string extraJson = "{}")
{
   if(!BotBridge_IsLiveRuntime()) return;
   BotBridge_LogEventEx("MANAGE", eventType, magic, eaName, symbol, tf, direction, detail, ticket,
                        BotBridge_SanitizeJsonObj(extraJson));
}

//+------------------------------------------------------------------+
//| Log broker order rejection / execution failure with full context |
//+------------------------------------------------------------------+
void BotBridge_LogOrderError(const ulong magic,
                             const string eaName,
                             const string symbol,
                             const ENUM_TIMEFRAMES tf,
                             const string direction,
                             const uint retcode,
                             const string retDesc,
                             const int lastErr,
                             const double reqPrice,
                             const double lots,
                             const double sl,
                             const double tp,
                             const string detail = "")
{
   if(!BotBridge_IsLiveRuntime()) return;

   int    digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   double bid    = SymbolInfoDouble(symbol, SYMBOL_BID);
   double ask    = SymbolInfoDouble(symbol, SYMBOL_ASK);
   double pt     = SymbolInfoDouble(symbol, SYMBOL_POINT);
   double spPts  = (pt > 0.0) ? ((ask - bid) / pt) : 0.0;

   string reason = StringFormat("Ret=%u %s (err=%d)%s",
                                retcode, retDesc, lastErr,
                                (StringLen(detail) > 0 ? (" | " + detail) : ""));

   string extra = StringFormat(
      "{\"retcode\":%u,\"retcode_desc\":\"%s\",\"last_error\":%d,\"lots\":%.2f,"
      "\"req_price\":%.*f,\"sl\":%.*f,\"tp\":%.*f,\"bid\":%.*f,\"ask\":%.*f,"
      "\"spread_pts\":%.1f,\"equity\":%.2f,\"free_margin\":%.2f}",
      retcode, BotBridge_JsonEscape(retDesc), lastErr, lots,
      digits, reqPrice, digits, sl, digits, tp, digits, bid, digits, ask,
      spPts, AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_MARGIN_FREE)
   );

   BotBridge_LogEventEx("ERROR", "ORDER_ERROR", magic, eaName, symbol, tf, direction, reason, 0, extra);
}

//+------------------------------------------------------------------+
//| Log EA Lifecycle (EA_STARTED with config, EA_STOPPED with reason)|
//+------------------------------------------------------------------+
void BotBridge_LogLifecycle(const string eventType,
                            const ulong magic,
                            const string eaName,
                            const string symbol,
                            const ENUM_TIMEFRAMES tf,
                            const string detail,
                            const string configJson = "{}")
{
   if(!BotBridge_IsLiveRuntime()) return;
   BotBridge_LogEventEx("INFO", eventType, magic, eaName, symbol, tf, "NONE", detail, 0, configJson);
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
   if(fh == INVALID_HANDLE)
   {
      FolderCreate(BRIDGE_ROOT_DIR, FILE_COMMON);
      FolderCreate(BRIDGE_HEARTBEATS_DIR, FILE_COMMON);
      fh = FileOpen(tmpPath, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(fh == INVALID_HANDLE) return;
   }

   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   bool paused = BotBridge_IsPaused(magic);

   string json = StringFormat(
      "{\"ts_utc\":\"%s\",\"ts_epoch\":%I64d,\"magic\":%I64u,\"ea\":\"%s\",\"symbol\":\"%s\","
      "\"tf\":\"%s\",\"status\":\"%s\",\"paused\":%s,\"detail\":\"%s\","
      "\"spread_pips\":%.2f,\"atr\":%.*f,\"account\":%I64d,\"balance\":%.2f,\"equity\":%.2f}\n",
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
      AccountInfoInteger(ACCOUNT_LOGIN),
      AccountInfoDouble(ACCOUNT_BALANCE),
      AccountInfoDouble(ACCOUNT_EQUITY)
   );

   FileWriteString(fh, json);
   FileClose(fh);
   FileMove(tmpPath, FILE_COMMON, dstPath, FILE_COMMON | FILE_REWRITE);
}

//+------------------------------------------------------------------+
//| Portfolio Exposure Caps (Max Global Trades & Max Per Symbol)     |
//+------------------------------------------------------------------+
#define BRIDGE_GV_PORTFOLIO_MUTEX "BOT_PF_MUTEX"
#define BRIDGE_GV_SYM_CLAIM_PFX   "BOT_CLAIM_"
#define BRIDGE_CLAIM_TTL_SEC      5

bool BotBridge_HasStringItem(const string &arr[], const string val)
{
   int n = ArraySize(arr);
   for(int i = 0; i < n; i++)
      if(arr[i] == val) return(true);
   return(false);
}

void BotBridge_AddUniqueString(string &arr[], const string val)
{
   if(StringLen(val) == 0 || BotBridge_HasStringItem(arr, val))
      return;
   int n = ArraySize(arr);
   ArrayResize(arr, n + 1);
   arr[n] = val;
}

string BotBridge_MakeClaimTag(const ulong magic, const string symToken)
{
   return(StringFormat("%I64u_%s", magic, symToken));
}

bool BotBridge_HasMagicSymbolActive(const ulong magic, const string symbol)
{
   string targetTok = BotBridge_CleanToken(symbol);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != magic) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      if(sym == symbol || BotBridge_CleanToken(sym) == targetTok)
         return(true);
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != magic) continue;
      string sym = OrderGetString(ORDER_SYMBOL);
      if(sym == symbol || BotBridge_CleanToken(sym) == targetTok)
         return(true);
   }
   return(false);
}

void BotBridge_CountPortfolioExposure(const string targetSymbol,
                                      int &outSymbolActive,
                                      int &outGlobalActive)
{
   outSymbolActive = 0;
   outGlobalActive = 0;

   string targetTok = BotBridge_CleanToken(targetSymbol);
   string activeClaims[];
   ArrayResize(activeClaims, 0);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      string tok = BotBridge_CleanToken(sym);
      ulong  mg  = (ulong)PositionGetInteger(POSITION_MAGIC);
      BotBridge_AddUniqueString(activeClaims, BotBridge_MakeClaimTag(mg, tok));
      outGlobalActive++;
      if(sym == targetSymbol || tok == targetTok)
         outSymbolActive++;
   }

   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      string sym = OrderGetString(ORDER_SYMBOL);
      string tok = BotBridge_CleanToken(sym);
      ulong  mg  = (ulong)OrderGetInteger(ORDER_MAGIC);
      BotBridge_AddUniqueString(activeClaims, BotBridge_MakeClaimTag(mg, tok));
      outGlobalActive++;
      if(sym == targetSymbol || tok == targetTok)
         outSymbolActive++;
   }

   if(!BotBridge_IsLiveRuntime())
      return;

   int pfxLen = StringLen(BRIDGE_GV_SYM_CLAIM_PFX);
   double nowSec = (double)(long)TimeLocal();
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
   {
      string gname = GlobalVariableName(i);
      if(StringFind(gname, BRIDGE_GV_SYM_CLAIM_PFX) != 0)
         continue;
      double claimSec = GlobalVariableGet(gname);
      if(claimSec <= 0.0 || (nowSec - claimSec) > BRIDGE_CLAIM_TTL_SEC)
      {
         GlobalVariableDel(gname);
         continue;
      }
      string claimTag = StringSubstr(gname, pfxLen);
      // Keyed as "<magic>_<symToken>"; do not double-count once MT5 lists that magic+symbol order/position
      if(BotBridge_HasStringItem(activeClaims, claimTag))
         continue;
      BotBridge_AddUniqueString(activeClaims, claimTag);
      outGlobalActive++;
      int sep = StringFind(claimTag, "_");
      string symTok = (sep >= 0) ? StringSubstr(claimTag, sep + 1) : claimTag;
      if(symTok == targetTok)
         outSymbolActive++;
   }
}

bool BotBridge_CheckPortfolioCaps(const string symbol,
                                  const int maxPerSymbol,
                                  const int maxGlobalTrades,
                                  string &outReason,
                                  string &outDetail)
{
   outReason = "";
   outDetail = "";
   if(maxPerSymbol <= 0 && maxGlobalTrades <= 0)
      return(true);

   int symActive = 0, globalActive = 0;
   BotBridge_CountPortfolioExposure(symbol, symActive, globalActive);

   if(maxPerSymbol > 0 && symActive >= maxPerSymbol)
   {
      outReason = "MAX_PER_SYMBOL";
      outDetail = StringFormat("%s active=%d/%d (global=%d/%d)",
                               symbol, symActive, maxPerSymbol, globalActive, maxGlobalTrades);
      return(false);
   }
   if(maxGlobalTrades > 0 && globalActive >= maxGlobalTrades)
   {
      outReason = "MAX_GLOBAL_TRADES";
      outDetail = StringFormat("global=%d/%d (%s active=%d)",
                               globalActive, maxGlobalTrades, symbol, symActive);
      return(false);
   }
   return(true);
}

bool BotBridge_AcquirePortfolioMutex()
{
   if(!GlobalVariableCheck(BRIDGE_GV_PORTFOLIO_MUTEX))
   {
      GlobalVariableTemp(BRIDGE_GV_PORTFOLIO_MUTEX);
      GlobalVariableSet(BRIDGE_GV_PORTFOLIO_MUTEX, 0.0);
   }
   for(int attempt = 0; attempt < 50; attempt++)
   {
      double nowSec = (double)(long)TimeLocal();
      if(nowSec <= 0.0) nowSec = 1.0;
      if(GlobalVariableSetOnCondition(BRIDGE_GV_PORTFOLIO_MUTEX, nowSec, 0.0))
         return(true);
      double cur = GlobalVariableGet(BRIDGE_GV_PORTFOLIO_MUTEX);
      if(cur > 0.0 && (nowSec - cur) > 5.0)
         GlobalVariableSetOnCondition(BRIDGE_GV_PORTFOLIO_MUTEX, 0.0, cur);
      Sleep(10);
   }
   return(false);
}

bool BotBridge_TryReservePortfolioSlot(const ulong magic,
                                       const string symbol,
                                       const int maxPerSymbol,
                                       const int maxGlobalTrades,
                                       string &outReason,
                                       string &outDetail)
{
   if(!BotBridge_IsLiveRuntime())
      return(BotBridge_CheckPortfolioCaps(symbol, maxPerSymbol, maxGlobalTrades, outReason, outDetail));

   if(maxPerSymbol <= 0 && maxGlobalTrades <= 0)
      return(true);

   if(!BotBridge_AcquirePortfolioMutex())
   {
      outReason = "PORTFOLIO_LOCK_BUSY";
      outDetail = StringFormat("Mutex timeout reserving slot for %s", symbol);
      return(false);
   }

   bool allowed = BotBridge_CheckPortfolioCaps(symbol, maxPerSymbol, maxGlobalTrades, outReason, outDetail);
   if(allowed)
   {
      string claimKey = BRIDGE_GV_SYM_CLAIM_PFX + BotBridge_MakeClaimTag(magic, BotBridge_CleanToken(symbol));
      GlobalVariableTemp(claimKey);
      GlobalVariableSet(claimKey, (double)(long)TimeLocal());
   }
   GlobalVariableSet(BRIDGE_GV_PORTFOLIO_MUTEX, 0.0);
   return(allowed);
}

void BotBridge_ReleasePortfolioSlot(const ulong magic, const string symbol, const bool orderSucceeded)
{
   if(!BotBridge_IsLiveRuntime())
      return;
   if(!orderSucceeded || BotBridge_HasMagicSymbolActive(magic, symbol))
      GlobalVariableDel(BRIDGE_GV_SYM_CLAIM_PFX + BotBridge_MakeClaimTag(magic, BotBridge_CleanToken(symbol)));
}

#endif // __BOT_BRIDGE_MQH__
