# Documentation Index (`docs/`)

All system manuals, preset handbooks, and deployment specifications live in this directory, alongside direct links to the repository-root overview files and per-module `README.md` guides.

---

## Core Manuals & Deployment Guides

| Document | Audience | What It Covers |
|---|---|---|
| [`SYSTEM_DOCUMENTATION.md`](./SYSTEM_DOCUMENTATION.md) | Traders, Operators & Engineers | Comprehensive **plain-English + technical** manual: every ICT Silver Bullet & 2022 rule, DST/NY time engine, liquidity/MSS/FVG/SMT math, risk & prop-firm guards, `Model=4` IS/OOS benchmarks, Bridge & Dashboard telemetry, and VPS migration/automation. |
| [`TRADING_GUIDE.md`](./TRADING_GUIDE.md) | Traders | Human go-to handbook for choosing `.set` presets, ICT input dictionary, session tables, and demo/live deployment tips. |
| [`AGENT_SETUP_SPEC.md`](./AGENT_SETUP_SPEC.md) | AI Agents & DevOps | Step-by-step VPS bootstrap, MetaEditor verification, and deployment specification (Phases 0–9 + verification gates). |
| [`README.md`](../README.md) | Everyone | Repository overview, portfolio matrix, SSH tunnel commands, and one-command deployment summary. |
| [`AGENTS.md`](../AGENTS.md) | AI Coding Agents | Engineering rules, unique magic numbers, MQL5 safety locks (`InpAllowLiveTrading=false`), and closed-bar conventions. |

---

## Strategy & Component Guides

| Module | Guide | Scope |
|---|---|---|
| **ICT Forex Suite** | [`ict_forex/README.md`](../ict_forex/README.md) | `ICT_Forex_SilverBullet_EA` (`610200`) & `ICT_Forex_2022_EA` (`620200`) + shared `ICTForex/*.mqh` libraries & presets. |
| **ICT Futures/Indices/Gold Suite** | [`ict_futures/README.md`](../ict_futures/README.md) | `ICT_Futures_SilverBullet_EA` (`630200`) & `ICT_Futures_2022_EA` (`640200`) + shared `ICTFutures/*.mqh` libraries & presets. |
| **MA 20/50/200 & MTF Pullback** | [`ma_20_50_200/README.md`](../ma_20_50_200/README.md) | `MA_20_50_200_EA` (`2050200`) & `MTF_TrendPullback_EA` (`515200`). |
| **Session Range Breakout** | [`session_range_breakout/README.md`](../session_range_breakout/README.md) | `SessionRangeBreakout_EA` (`710100`). |
| **Donchian Turtle Breakout** | [`donchian_turtle_breakout/README.md`](../donchian_turtle_breakout/README.md) | `DonchianTurtle_EA` (`720200`). |
| **Bollinger + RSI Mean Reversion** | [`bollinger_rsi_mean_reversion/README.md`](../bollinger_rsi_mean_reversion/README.md) | `BollingerRSI_MeanRev_EA` (`730300`). |
| **Dashboard Bridge** | [`bridge/README.md`](../bridge/README.md) | `Dashboard_Bridge_EA` (`900001`) & shared `BotBridge.mqh` telemetry library. |
