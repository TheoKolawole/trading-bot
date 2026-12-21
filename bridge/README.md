# MT5 Dashboard Bridge (`bridge/`)

Connects your live MetaTrader 5 terminal to the Web Command Center (`dashboard/`) with **zero external DLLs** and **zero WebRequest dependencies** using atomic file I/O inside `Common\Files\trading_bridge\`.

## Files

- `include/BotBridge/BotBridge.mqh` — Shared library imported by all 9 trading EAs for Dashboard Pause/Start control, live heartbeats, and structured JSONL signal/skip/fill telemetry. (Automatically disabled in Strategy Tester so backtests run at full speed.)
- `src/Dashboard_Bridge_EA.mq5` (`Magic 900001`) — Attach to **one chart** (any symbol/timeframe) to stream live account/positions/orders/quotes/MFE-MAE/history every second and execute Dashboard commands (Pause/Resume, Place Trade, Close/Partial, Break-Even, Modify SL/TP, Emergency Flatten).
- `presets/bridge_default.set` — Demo-safe default preset (`InpAllowLiveTrading = false`, `InpMaxManualLots = 2.0`, `InpMaxManualRiskPct = 2.0`).
