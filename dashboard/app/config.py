from dataclasses import dataclass
import json
import os
from pathlib import Path

BRIDGE_DIR = Path(
    os.getenv(
        "BRIDGE_DIR",
        "/mt5_config/.wine/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files/trading_bridge",
    )
)
MT5_LOGS_DIR = Path(
    os.getenv(
        "MT5_LOGS_DIR",
        "/mt5_config/.wine/drive_c/Program Files/MetaTrader 5/logs",
    )
)
MT5_EXPERTS_LOGS_DIR = Path(
    os.getenv(
        "MT5_EXPERTS_LOGS_DIR",
        os.getenv("MQL5_LOGS_DIR", str(MT5_LOGS_DIR.parent / "MQL5" / "Logs")),
    )
)
MQL5_LOGS_DIR = MT5_EXPERTS_LOGS_DIR
DB_PATH = Path(os.getenv("DB_PATH", "/data/trading_dashboard.db"))


@dataclass(frozen=True)
class WorkspaceConfig:
    id: str
    label: str
    description: str
    bridge_dir: Path
    mt5_logs_dir: Path
    mql5_logs_dir: Path
    db_path: Path


def load_workspaces() -> list[WorkspaceConfig]:
    raw_json = os.getenv("DASHBOARD_WORKSPACES_JSON", "").strip()
    if raw_json:
        items = json.loads(raw_json)
        out: list[WorkspaceConfig] = []
        for idx, item in enumerate(items):
            logs_dir = Path(item.get("mt5_logs_dir", str(MT5_LOGS_DIR)))
            out.append(
                WorkspaceConfig(
                    id=str(item["id"]),
                    label=str(item["label"]),
                    description=str(item.get("description", "")),
                    bridge_dir=Path(item["bridge_dir"]),
                    mt5_logs_dir=logs_dir,
                    mql5_logs_dir=Path(item.get("mql5_logs_dir", str(logs_dir.parent / "MQL5" / "Logs"))),
                    db_path=Path(item.get("db_path", str(DB_PATH.parent / f"trading_dashboard_{item['id']}.db"))),
                )
            )
        if out:
            return out

    _cookie_hint = os.getenv("DASHBOARD_COOKIE_NAME", "tbot_session").lower()
    _default_primary_id = "lab2" if "lab2" in _cookie_hint else ("apex" if "lab" in _cookie_hint else "ict")
    _default_primary_label = (
        "Lab2 High-RR"
        if _default_primary_id == "lab2"
        else ("Apex High-RR" if _default_primary_id == "apex" else "ICT Suite")
    )
    _default_primary_desc = (
        "14-Pair Asymmetric >=2.1R Forex Portfolio (<=6% DD)"
        if _default_primary_id == "lab2"
        else (
            "Multi-Regime Asymmetric 2.2R-2.4R Portfolio"
            if _default_primary_id == "apex"
            else "ICT Forex & Futures Killzones / Silver Bullet"
        )
    )

    workspaces = [
        WorkspaceConfig(
            id=os.getenv("DASHBOARD_PRIMARY_ID", _default_primary_id),
            label=os.getenv("DASHBOARD_PRIMARY_LABEL", _default_primary_label),
            description=os.getenv("DASHBOARD_PRIMARY_DESC", _default_primary_desc),
            bridge_dir=BRIDGE_DIR,
            mt5_logs_dir=MT5_LOGS_DIR,
            mql5_logs_dir=MT5_EXPERTS_LOGS_DIR,
            db_path=DB_PATH,
        )
    ]

    apex_root = Path(os.getenv("APEX_MT5_ROOT", "/mt5_config_apex"))
    apex_bridge = os.getenv("APEX_BRIDGE_DIR", "").strip()
    if apex_bridge or apex_root.exists():
        bdir = Path(apex_bridge) if apex_bridge else (apex_root / ".wine/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files/trading_bridge")
        tlogs = Path(os.getenv("APEX_MT5_LOGS_DIR", str(apex_root / ".wine/drive_c/Program Files/MetaTrader 5/logs")))
        xlogs = Path(os.getenv("APEX_MQL5_LOGS_DIR", str(apex_root / ".wine/drive_c/Program Files/MetaTrader 5/MQL5/Logs")))
        adb = Path(os.getenv("APEX_DB_PATH", str(DB_PATH.parent / "trading_dashboard_apex.db")))
        workspaces.append(
            WorkspaceConfig(
                id=os.getenv("DASHBOARD_APEX_ID", "apex"),
                label=os.getenv("DASHBOARD_APEX_LABEL", "Apex High-RR"),
                description=os.getenv("DASHBOARD_APEX_DESC", "Multi-Regime Asymmetric 2.2R-2.4R Portfolio"),
                bridge_dir=bdir,
                mt5_logs_dir=tlogs,
                mql5_logs_dir=xlogs,
                db_path=adb,
            )
        )

    lab2_root = Path(os.getenv("LAB2_MT5_ROOT", "/mt5_config_lab2"))
    lab2_bridge = os.getenv("LAB2_BRIDGE_DIR", "").strip()
    if lab2_bridge or lab2_root.exists():
        bdir = Path(lab2_bridge) if lab2_bridge else (lab2_root / ".wine/drive_c/users/trader/AppData/Roaming/MetaQuotes/Terminal/Common/Files/trading_bridge")
        tlogs = Path(os.getenv("LAB2_MT5_LOGS_DIR", str(lab2_root / ".wine/drive_c/Program Files/MetaTrader 5/logs")))
        xlogs = Path(os.getenv("LAB2_MQL5_LOGS_DIR", str(lab2_root / ".wine/drive_c/Program Files/MetaTrader 5/MQL5/Logs")))
        ldb = Path(os.getenv("LAB2_DB_PATH", str(DB_PATH.parent / "trading_dashboard_lab2.db")))
        workspaces.append(
            WorkspaceConfig(
                id=os.getenv("DASHBOARD_LAB2_ID", "lab2"),
                label=os.getenv("DASHBOARD_LAB2_LABEL", "Lab2 High-RR"),
                description=os.getenv("DASHBOARD_LAB2_DESC", "14-Pair Asymmetric >=2.1R Forex Portfolio (<=6% DD)"),
                bridge_dir=bdir,
                mt5_logs_dir=tlogs,
                mql5_logs_dir=xlogs,
                db_path=ldb,
            )
        )
    return workspaces


WORKSPACES: list[WorkspaceConfig] = load_workspaces()
WORKSPACES_BY_ID: dict[str, WorkspaceConfig] = {w.id: w for w in WORKSPACES}
DEFAULT_WORKSPACE_ID: str = WORKSPACES[0].id
LOG_RETENTION_DAYS = int(os.getenv("LOG_RETENTION_DAYS", "30"))
MAX_ACTIVITY_ROWS = int(os.getenv("MAX_ACTIVITY_ROWS", os.getenv("ACTIVITY_LOG_RETENTION_ROWS", "100000")))
ACTIVITY_LOG_RETENTION_ROWS = MAX_ACTIVITY_ROWS

DASHBOARD_USERNAME = os.getenv("DASHBOARD_USERNAME", "admin")
DASHBOARD_PASSWORD = os.getenv("DASHBOARD_PASSWORD", "")
DASHBOARD_PASSWORD_HASH = os.getenv("DASHBOARD_PASSWORD_HASH", "")
DASHBOARD_SESSION_SECRET = os.getenv("DASHBOARD_SESSION_SECRET", "")
DASHBOARD_COOKIE_NAME = os.getenv("DASHBOARD_COOKIE_NAME", "tbot_session")
DASHBOARD_SECURE_COOKIE = os.getenv("DASHBOARD_SECURE_COOKIE", "true").lower() in ("1", "true", "yes")
DASHBOARD_ALLOW_LIVE_TRADING = os.getenv("DASHBOARD_ALLOW_LIVE_TRADING", "false").lower() in ("1", "true", "yes")
SESSION_TTL_SECONDS = int(os.getenv("DASHBOARD_SESSION_TTL", "86400"))

# Canonical registry of all 9 automated EAs + Manual Dashboard execution
STRATEGIES = [
    {
        "magic": 610200,
        "name": "ICT_Forex_SilverBullet_EA",
        "label": "ICT Forex Silver Bullet",
        "family": "ICT Forex",
        "regime": "1h NY Windows (London 03-04, NY AM 10-11, NY PM 14-15)",
        "default_tf": "M5",
        "controllable": True,
    },
    {
        "magic": 620200,
        "name": "ICT_Forex_2022_EA",
        "label": "ICT Forex 2022 Mentorship",
        "family": "ICT Forex",
        "regime": "Killzone Sweep -> MSS -> P/D FVG -> Liquidity TP",
        "default_tf": "M5 / M15",
        "controllable": True,
    },
    {
        "magic": 630200,
        "name": "ICT_Futures_SilverBullet_EA",
        "label": "ICT Futures Silver Bullet",
        "family": "ICT Futures",
        "regime": "Indices/Gold Handles, ONH/ONL, 09:30 OR, EOD Flatten",
        "default_tf": "M5 / M15",
        "controllable": True,
    },
    {
        "magic": 640200,
        "name": "ICT_Futures_2022_EA",
        "label": "ICT Futures 2022 Mentorship",
        "family": "ICT Futures",
        "regime": "Indices/Gold Killzones, Skip NY Lunch, EOD Flatten",
        "default_tf": "M5 / M15",
        "controllable": True,
    },
    {
        "magic": 515200,
        "name": "MTF_TrendPullback_EA",
        "label": "MTF Trend Pullback",
        "family": "Moving Average",
        "regime": "H1 20/50/200 Trend -> M15/M5 Pullback or 9/21 Cross",
        "default_tf": "M15 / M5",
        "controllable": True,
    },
    {
        "magic": 2050200,
        "name": "MA_20_50_200_EA",
        "label": "MA 20/50/200 Swing",
        "family": "Moving Average",
        "regime": "Single-TF 20/50/200 Crossover & Pullback + ADX",
        "default_tf": "H4 / H1",
        "controllable": True,
    },
    {
        "magic": 710100,
        "name": "SessionRangeBreakout_EA",
        "label": "Session Range Breakout",
        "family": "Breakout",
        "regime": "Asian / Pre-NY Range Box -> London/NY Expansion",
        "default_tf": "M15",
        "controllable": True,
    },
    {
        "magic": 720200,
        "name": "DonchianTurtle_EA",
        "label": "Donchian Turtle Breakout",
        "family": "Breakout",
        "regime": "Turtle Sys1 (20/10) & Sys2 (55/20) + Pyramiding",
        "default_tf": "H1 / H4",
        "controllable": True,
    },
    {
        "magic": 730300,
        "name": "BollingerRSI_MeanRev_EA",
        "label": "Bollinger RSI MeanRev",
        "family": "Mean Reversion",
        "regime": "Low-ADX Bollinger Re-Entry + RSI Extremes",
        "default_tf": "M15 / H1",
        "controllable": True,
    },
    {
        "magic": 2050247,
        "name": "PortfolioMA_EA",
        "label": "Portfolio MA Top-6 (2.40R)",
        "family": "Apex High-RR",
        "regime": "6-FX H1 20/50/200 EMA Cross + H4/D1 Align (07-19 UTC)",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 750635,
        "name": "ApexMultiRegime_EA",
        "label": "AMR Gold Rebound (2.30R)",
        "family": "Apex High-RR",
        "regime": "XAUUSDm 18-21 UTC NY-Close WPR<-80 + D1 EMA20>50",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 740430,
        "name": "PortfolioBreakout_EA",
        "label": "PBRK Gold M30 Squeeze (2.40R)",
        "family": "Apex High-RR",
        "regime": "XAUUSDm 07-17 UTC Keltner+BB Squeeze Breakout",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 740434,
        "name": "PortfolioMeanRev_EA",
        "label": "PMR GBPUSD H1 Pullback (2.30R)",
        "family": "Apex High-RR",
        "regime": "GBPUSDm H1 Trend EMA Pullback + H4 ADX>=24",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 740436,
        "name": "PortfolioMeanRev_EA",
        "label": "PMR H1 Sweep Top-4 (2.30R)",
        "family": "Apex High-RR",
        "regime": "4-FX H1 Liquidity Sweep-in-Trend (No EURJPYm)",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 740435,
        "name": "PortfolioMeanRev_EA",
        "label": "PMR M30 Sweep Top-5 (2.30R)",
        "family": "Apex High-RR",
        "regime": "5-FX M30 Liquidity Sweep-in-Trend (No EURJPYm)",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 710106,
        "name": "SessionRangeBreakout_EA",
        "label": "SRB USTEC NY Breakout (2.20R)",
        "family": "Apex High-RR",
        "regime": "USTECm M15 Pre-NY Box (08-13 -> 13-19 UTC)",
        "default_tf": "M15",
        "controllable": True,
    },
    {
        "magic": 750621,
        "name": "ApexMultiRegime_EA",
        "label": "AMR JP225 D1 RSI2 (2.20R)",
        "family": "Apex High-RR",
        "regime": "JP225m D1 RSI(2)<10 Pullback in EMA50>200 Uptrend",
        "default_tf": "D1",
        "controllable": True,
    },
    {
        "magic": 20261102,
        "name": "PoolA_Core_EA",
        "label": "PoolA EURUSDm M30 (2.22R)",
        "family": "Lab2 High-RR",
        "regime": "EURUSDm M30 Sweep-Pin Mean Reversion (11-22 UTC)",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20261106,
        "name": "PoolA_Core_EA",
        "label": "PoolA GBPCADm H1 (3.50R Runner)",
        "family": "Lab2 High-RR",
        "regime": "GBPCADm H1 Inside-Bar Trend Breakout + Runner Trail",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 20261201,
        "name": "PoolB_MeanRev_EA",
        "label": "PoolB AUDUSDm M30 (3.00R Runner)",
        "family": "Lab2 High-RR",
        "regime": "AUDUSDm M30 Sweep Z-Score Mean Reversion + Runner Trail",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20261207,
        "name": "PoolB_MeanRev_EA",
        "label": "PoolB NZDCADm H1 (3.00R Runner)",
        "family": "Lab2 High-RR",
        "regime": "NZDCADm H1 Bollinger Turn Mean Reversion + Runner Trail",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 20261205,
        "name": "PoolB_MeanRev_EA",
        "label": "PoolB NZDUSDm H1 (2.38R)",
        "family": "Lab2 High-RR",
        "regime": "NZDUSDm H1 Bollinger Turn Mean Reversion",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 20261302,
        "name": "PoolC_MeanRevert_EA",
        "label": "PoolC AUDJPYm M30 (2.12R)",
        "family": "Lab2 High-RR",
        "regime": "AUDJPYm M30 Bollinger Turn Mean Reversion (00-12 UTC)",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20261303,
        "name": "PoolC_MeanRevert_EA",
        "label": "PoolC CADJPYm M15 (2.15R)",
        "family": "Lab2 High-RR",
        "regime": "CADJPYm M15 Long-Only Bollinger Turn (12-14 UTC)",
        "default_tf": "M15",
        "controllable": True,
    },
    {
        "magic": 20261301,
        "name": "PoolC_MeanRevert_EA",
        "label": "PoolC GBPJPYm M15 (2.18R)",
        "family": "Lab2 High-RR",
        "regime": "GBPJPYm M15 Long-Only Bollinger Turn (11-18 UTC)",
        "default_tf": "M15",
        "controllable": True,
    },
    {
        "magic": 20261321,
        "name": "PoolC_TrendSweep_EA",
        "label": "PoolC USDJPYm M30 (2.16R)",
        "family": "Lab2 High-RR",
        "regime": "USDJPYm M30 Long-Only Sweep-Pin Trend",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20261405,
        "name": "PoolD_Core_EA",
        "label": "PoolD CADCHFm M30 (2.25R)",
        "family": "Lab2 High-RR",
        "regime": "CADCHFm M30 Keltner-RSI Pullback",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20261401,
        "name": "PoolD_Core_EA",
        "label": "PoolD USDCADm H1 (2.24R)",
        "family": "Lab2 High-RR",
        "regime": "USDCADm H1 VolSqueeze Retest",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 20260414,
        "name": "SwingStructure_Reversal_EA",
        "label": "SwingStructure AUDNZDm M30 (2.22R)",
        "family": "Lab2 High-RR",
        "regime": "AUDNZDm M30 Swing Structure Reversal",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20261101,
        "name": "TrendPullback_MTF_EA",
        "label": "TrendPullback EURCADm M30 (2.22R)",
        "family": "Lab2 High-RR",
        "regime": "EURCADm M30 MTF Pullback-BB Mean Reversion",
        "default_tf": "M30",
        "controllable": True,
    },
    {
        "magic": 20260104,
        "name": "TrendPullback_MTF_EA",
        "label": "TrendPullback GBPUSDm H1 (2.11R)",
        "family": "Lab2 High-RR",
        "regime": "GBPUSDm H1 MTF Pullback-BB Mean Reversion",
        "default_tf": "H1",
        "controllable": True,
    },
    {
        "magic": 900001,
        "name": "Dashboard_Manual",
        "label": "Dashboard Manual Desk",
        "family": "Manual",
        "regime": "Direct Manual Execution via Command Center",
        "default_tf": "Manual",
        "controllable": False,
    },
]

STRATEGY_BY_MAGIC = {s["magic"]: s for s in STRATEGIES}


def strategies_for_workspace(workspace_id: str) -> list[dict]:
    if workspace_id == "apex":
        return [s for s in STRATEGIES if s.get("family") in ("Apex High-RR", "Manual")]
    if workspace_id == "lab2":
        return [s for s in STRATEGIES if s.get("family") in ("Lab2 High-RR", "Manual")]
    return [s for s in STRATEGIES if s.get("family") not in ("Apex High-RR", "Lab2 High-RR")]


def strategy_label(magic: int) -> str:
    if magic in STRATEGY_BY_MAGIC:
        return STRATEGY_BY_MAGIC[magic]["label"]
    if magic == 0:
        return "Manual (MT5 Terminal)"
    return f"EA #{magic}"
