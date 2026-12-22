#!/usr/bin/env bash
# Enable AutoTrading in Config/common.ini and attach all 8 validated live charts
# (7 ICT Forex/Futures charts + Dashboard_Bridge_EA) to MT5's Default chart profile.
set -euo pipefail

RISK_PCT="${1:-0.50}"

if [ -z "${CONTAINER_NAME:-}" ]; then
    if docker ps --format '{{.Names}}' | grep -qx "forex-mt5-suite"; then
        CONTAINER_NAME="forex-mt5-suite"
    elif docker ps --format '{{.Names}}' | grep -qx "forex-mt5-wine"; then
        CONTAINER_NAME="forex-mt5-wine"
    else
        CONTAINER_NAME="forex-mt5-suite"
    fi
fi

if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "ERROR: Container '${CONTAINER_NAME}' is not running." >&2
    exit 1
fi

echo "==> Attaching 8 validated live charts (InpRiskPercent=${RISK_PCT}%) and enabling AutoTrading in '${CONTAINER_NAME}'..."

docker exec -i -e RISK_PCT="${RISK_PCT}" "${CONTAINER_NAME}" bash -euo pipefail -s <<'CONT_EOF'
WINEPREFIX="${WINEPREFIX:-/config/.wine}"
MT5_EXE="$(find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
    -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"
if [ -z "${MT5_EXE}" ]; then
    echo "ERROR: terminal64.exe not found inside container." >&2
    exit 1
fi
MT5_DIR="$(dirname "${MT5_EXE}")"

# Stop live terminal gracefully before modifying Config/common.ini and Profiles/Charts/Default
pkill -fi '[t]erminal64\.exe' || true
for _ in $(seq 1 25); do
    pgrep -fi '[t]erminal64\.exe' >/dev/null 2>&1 || break
    sleep 0.5
done

python3 - "${MT5_DIR}" "${RISK_PCT}" <<'PYEOF'
import os
import pathlib
import sys

mt5 = pathlib.Path(sys.argv[1])
risk_pct = sys.argv[2]
presets_dir = mt5 / "MQL5/Presets"
charts_dir = mt5 / "MQL5/Profiles/Charts/Default"
charts_dir.mkdir(parents=True, exist_ok=True)

# Clean old chart files
for old in charts_dir.glob("chart*.chr"):
    old.unlink()

# Update Config/common.ini cleanly (single UTF-16LE BOM, no duplicate sections)
cini = mt5 / "Config/common.ini"
clean_lines = []
if cini.exists():
    raw = cini.read_bytes().decode("utf-16-le", "ignore").lstrip("\ufeff").replace("\r\n", "\n")
    seen_sections = set()
    cur_sec = None
    for line in raw.splitlines():
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            cur_sec = s
            if cur_sec in seen_sections or cur_sec == "[Experts]":
                cur_sec = None
                continue
            seen_sections.add(cur_sec)
            clean_lines.append(s)
        elif cur_sec is not None:
            clean_lines.append(line)

clean_lines += [
    "[Experts]",
    "Enabled=1",
    "Account=0",
    "Profile=0",
    "AllowDllImport=0",
    "AllowLiveTrading=1",
    "AllowWebRequest=0",
]
cini.parent.mkdir(parents=True, exist_ok=True)
cini.write_bytes(b"\xff\xfe" + ("\r\n".join(clean_lines) + "\r\n").encode("utf-16-le"))

def read_set_inputs(set_name, overrides=None):
    overrides = overrides or {}
    path = presets_dir / set_name
    if not path.exists():
        raise FileNotFoundError(f"Missing preset: {path}")
    lines = []
    for raw_line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        s = raw_line.strip()
        if not s or s.startswith(";") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        k = k.strip()
        v = overrides.get(k, v.strip())
        lines.append(f"{k}={v}")
    return "\n".join(lines)

specs = [
    ("chart01.chr", 133000000000000101, "EURUSDm", "Euro vs US Dollar", 0, 15, 5,
     "ICT_Forex_2022_EA", "Experts\\ICT_Forex_2022_EA.ex5", "fx_ict2022_m15_h4_swing.set", {"InpRiskPercent": risk_pct}),
    ("chart02.chr", 133000000000000102, "EURUSDm", "Euro vs US Dollar", 0, 15, 5,
     "ICT_Forex_SilverBullet_EA", "Experts\\ICT_Forex_SilverBullet_EA.ex5", "fx_sb_m5_london_nyam.set", {"InpRiskPercent": risk_pct}),
    ("chart03.chr", 133000000000000103, "GBPUSDm", "Great Britain Pound vs US Dollar", 0, 15, 5,
     "ICT_Forex_2022_EA", "Experts\\ICT_Forex_2022_EA.ex5", "fx_ict2022_m5_h1_default.set", {"InpRiskPercent": risk_pct}),
    ("chart04.chr", 133000000000000104, "US500m", "US 500 Index", 0, 5, 2,
     "ICT_Futures_2022_EA", "Experts\\ICT_Futures_2022_EA.ex5", "fut_ict2022_es_us500_m5_retest.set", {"InpRiskPercent": risk_pct}),
    ("chart05.chr", 133000000000000105, "US500m", "US 500 Index", 0, 5, 2,
     "ICT_Futures_SilverBullet_EA", "Experts\\ICT_Futures_SilverBullet_EA.ex5", "fut_sb_es_us500_m5_retest.set", {"InpRiskPercent": risk_pct}),
    ("chart06.chr", 133000000000000106, "USTECm", "US Tech 100 Index", 0, 5, 2,
     "ICT_Futures_SilverBullet_EA", "Experts\\ICT_Futures_SilverBullet_EA.ex5", "fut_sb_nq_ustec_m5_retest.set", {"InpRiskPercent": risk_pct}),
    ("chart07.chr", 133000000000000107, "USTECm", "US Tech 100 Index", 0, 5, 2,
     "ICT_Futures_2022_EA", "Experts\\ICT_Futures_2022_EA.ex5", "fut_ict2022_nq_ustec_m5_retest.set", {"InpRiskPercent": risk_pct}),
    ("chart08.chr", 133000000000000108, "EURUSDm", "Euro vs US Dollar", 1, 1, 5,
     "Dashboard_Bridge_EA", "Experts\\Dashboard_Bridge_EA.ex5", "bridge_default.set", {}),
]

order_lines = []
for fname, cid, sym, desc, ptype, psize, digits, ename, epath, set_name, overrides in specs:
    inputs_block = read_set_inputs(set_name, overrides)
    chr_txt = f"""<chart>
id={cid}
symbol={sym}
description={desc}
period_type={ptype}
period_size={psize}
digits={digits}
tick_size=0.000000
scale=16
mode=1
grid=1
scroll=1
shift=0
shift_size=20.000000
ticker=1
bidline=1
tradelines=1
tradehistory=1
window_type=1
background_color=0
foreground_color=16777215
barup_color=65280
bardown_color=65280
bullcandle_color=0
bearcandle_color=16777215
chartline_color=65280
volumes_color=3329330
grid_color=10061943
bidline_color=10061943
askline_color=255
lastline_color=49152
stops_color=255
windows_total=1
<window>
height=100.000000
objects=0
<indicator>
name=Main
path=
apply=1
show_data=1
expertmode=0
fixed_height=-1
</indicator>
</window>
<expert>
name={ename}
path={epath}
expertmode=5
<inputs>
{inputs_block}
</inputs>
</expert>
</chart>
"""
    (charts_dir / fname).write_bytes(b"\xff\xfe" + chr_txt.replace("\n", "\r\n").encode("utf-16-le"))
    order_lines.append(fname)

(charts_dir / "order.wnd").write_bytes(b"\xff\xfe" + ("\r\n".join(order_lines) + "\r\n").encode("utf-16-le"))
print(f"==> Wrote {len(specs)} chart files to {charts_dir}")
PYEOF

# Wait for start.sh watchdog to restart terminal64.exe
for _ in $(seq 1 30); do
    pgrep -fi '[t]erminal64\.exe' >/dev/null 2>&1 && break
    sleep 1
done
echo "==> MT5 restarted with all 8 charts and AutoTrading enabled."
CONT_EOF
