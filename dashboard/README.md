# Trading Bot Command Center (`dashboard/`)

FastAPI + SQLite + WebSocket live monitoring, analytics, journaling, and execution desk for MetaTrader 5 via `Dashboard_Bridge_EA` (Magic `900001`).

## Features

- **Portfolio Overview**: Portfolio Command Hero (live equity, unrealized delta badge, balance/leverage/free-margin metadata, equity sparkline, quick `New trade` & `Pause/Resume EAs` actions), 4-card symmetric KPI strip (**Floating P&L**, **Today Realized**, **Margin & Exposure**, and **Active Risk / Target** showing open risk `$`/`%` and expected TP `$`), interactive **Equity / Closed P&L / Drawdown** curve with TradingView-style right-edge value tags, Win-Rate donut & 8-metric performance card, searchable & sortable Open Positions (`Strategy / TF`, `Risk / Target`, live R bars, inline `SL/TP` modify / `BE` / `50%` / `Close` actions), clickable Strategy Scoreboard, Daily P&L bars, and 26-week Activity Calendar heatmap.
- **Position & Trade Inspector Drawer**: Clicking any open position, closed trade row, journal inspect button, or `#ticket` log chip opens a live-updating slide-over drawer with a Price Ladder (`Stop Loss` / `Entry` / `Current or Exit` / `Take Profit`), live streaming tick tape with Entry/SL/TP reference lines, exact `Amount Risked`, `At Risk Now / Locked at SL`, `Expected Profit (TP)`, `Planned` vs `Remaining R:R`, MFE/MAE excursion strip, Strategy / Timeframe / Magic / Comments metadata, Entry Signals & Indicator Features, Execution & Account Context (slippage, spread, ATR, entry equity), and a chronological Lifecycle Timeline with expandable JSON payloads.
- **Trade Desk**: Institutional fractional-pip FX Bid/Ask buttons, spread badge, Market / Limit / Stop selector, Auto Risk % or Fixed Lot sizing with preset chips, live Risk/Reward (`$`) & SL/Entry/TP visual ruler, **Live Streaming Tick Tape** chart with planned Entry / SL / TP level lines, clickable Market Watch, open positions quick panel (`Risk / TP` + click-to-inspect), and typed `FLATTEN` emergency kill switch.
- **Strategy Control**: Per-EA status cards (Live / Paused / Standby) with 90-day P&L sparklines, live chart heartbeats & spread/detail telemetry, open count & open risk (`$`/`R`), Pause / Resume individual or all EAs, filter tabs, search, and one-click jumps to strategy Analytics & Journal.
- **Analytics & Learning**: Automated insights, 12 balanced performance & execution KPIs, Cumulative P&L + Drawdown overlay, **Winners vs. Losers Profile** comparison card, R-multiple distribution histogram, Signal Funnel & Skip diagnostics, MFE vs MAE excursion scatter, Entry Hour & Weekday breakdowns, Symbol & Monthly summaries, Long vs Short split bar, Exit Reason & Feature/Confluence attribution, plus CSV / ML JSONL / Telemetry JSON exports.
- **Trade Journal**: Full searchable, filterable, sortable, paginated closed-trade ledger with Strategy/Timeframe badges, Risk/Expected TP metrics, expandable trade detail panels (MAE → Entry → Realized → MFE excursion strip and structured feature tags), and one-click `Open full inspector ->` drill-down.
- **Activity, MT5 Native & Audit Logs**: Telemetry health strip, severity filters, structured JSONL event inspector with timeframe pills, clickable `#ticket` inspector pills, and live tail toggle, native MQL5 Experts & MT5 Terminal log viewer with search highlighting, and dashboard security/control audit trail.
- **Desk UX**: Dark (default) & Light themes, Comfortable & Compact density modes, collapsible sidebar with **Sidebar Workspace Pulse Strip** (`ICT Suite` / `Apex High-RR` / `Lab2 High-RR` live equity, P&L, positions & risk), mobile drawer & bottom nav, multi-workspace portfolio switcher, live FX session indicators & UTC clock, live quote ticker strip, and `Ctrl+K` Command Palette (including quick-inspect open positions) + keyboard shortcuts (`1–6`, `R`, `T`, `[`, `/`, `?`).
- **Security**: Zero third-party CDN assets (strict CSP), PBKDF2 password hashing, HttpOnly `SameSite=Strict` cookies, CSRF header guard, brute-force login rate limiting, and `DASHBOARD_ALLOW_LIVE_TRADING=false` safety lock.

## Local Development (Without MT5)

Run the dashboard locally against the built-in mock MT5 bridge (`dashboard/dev/mock_bridge.py`):

```bash
pip install -r dashboard/requirements.txt
python dashboard/dev/run_dev.py
```

Open `http://127.0.0.1:8085` and sign in with `admin` / `admin`. Mock state is stored under `dashboard/dev/.mock/` (git-ignored).
