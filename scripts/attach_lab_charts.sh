#!/usr/bin/env bash
# Enable AutoTrading in Config/common.ini and attach all 8 frozen Option B charts
# plus Dashboard_Bridge_EA to the isolated lab MT5 container (forex-mt5-lab).
# Never touches forex-mt5-suite or /home/trading/bots/trading-bot.
set -euo pipefail

CONTAINER_NAME="${CONTAINER_NAME:-forex-mt5-lab}"

if [ "${CONTAINER_NAME}" = "forex-mt5-suite" ] || [ "${CONTAINER_NAME}" = "forex-mt5-wine" ]; then
    echo "FATAL: attach_lab_charts.sh is strictly for the isolated lab container (got '${CONTAINER_NAME}')." >&2
    exit 1
fi

if ! docker ps --format '{{.Names}}' | grep -qx "${CONTAINER_NAME}"; then
    echo "ERROR: Lab container '${CONTAINER_NAME}' is not running." >&2
    exit 1
fi

echo "==> Attaching 8 Option B charts + Dashboard_Bridge_EA and enabling AutoTrading in '${CONTAINER_NAME}'..."

docker exec -i "${CONTAINER_NAME}" bash -euo pipefail -s <<'CONT_EOF'
WINEPREFIX="${WINEPREFIX:-/config/.wine}"
MT5_EXE="$(find "${WINEPREFIX}/drive_c/Program Files" "${WINEPREFIX}/drive_c/Program Files (x86)" \
    -maxdepth 3 -type f -iname "terminal64.exe" 2>/dev/null | head -n 1 || true)"
if [ -z "${MT5_EXE}" ]; then
    echo "ERROR: terminal64.exe not found inside lab container." >&2
    exit 1
fi
MT5_DIR="$(dirname "${MT5_EXE}")"

# Stop lab terminal gracefully before modifying Config/common.ini and Profiles/Charts/Default
pkill -fi '[t]erminal64\.exe' || true
for _ in $(seq 1 25); do
    pgrep -fi '[t]erminal64\.exe' >/dev/null 2>&1 || break
    sleep 0.5
done

python3 - "${MT5_DIR}" <<'PYEOF'
import pathlib
import sys

mt5 = pathlib.Path(sys.argv[1])
presets_dir = mt5 / "MQL5/Presets"
experts_dir = mt5 / "MQL5/Experts"
charts_dir = mt5 / "MQL5/Profiles/Charts/Default"
charts_dir.mkdir(parents=True, exist_ok=True)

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
    ("chart01.chr", 134000000000000201, "USDJPYm", "US Dollar vs Yen", 1, 1, 3,
     "PortfolioMA_EA", "Experts\\PortfolioMA_EA.ex5", "pma_h1_top6_r20_rr24.set", {}),
    ("chart02.chr", 134000000000000202, "XAUUSDm", "Gold vs US Dollar", 1, 1, 2,
     "ApexMultiRegime_EA", "Experts\\ApexMultiRegime_EA.ex5", "amr_gold_18_21_wpr80_rr23.set", {}),
    ("chart03.chr", 134000000000000203, "XAUUSDm", "Gold vs US Dollar", 0, 30, 2,
     "PortfolioBreakout_EA", "Experts\\PortfolioBreakout_EA.ex5", "pbrk_m30_sqz_xau_day_rr24.set", {}),
    ("chart04.chr", 134000000000000204, "GBPUSDm", "Great Britain Pound vs US Dollar", 1, 1, 5,
     "PortfolioMeanRev_EA", "Experts\\PortfolioMeanRev_EA.ex5", "pmr_h1_gbpusd_pb_rr22.set", {}),
    ("chart05.chr", 134000000000000205, "GBPUSDm", "Great Britain Pound vs US Dollar", 1, 1, 5,
     "PortfolioMeanRev_EA", "Experts\\PortfolioMeanRev_EA.ex5", "pmr_h1_sweep_top4_rr23.set", {}),
    ("chart06.chr", 134000000000000206, "EURUSDm", "Euro vs US Dollar", 0, 30, 5,
     "PortfolioMeanRev_EA", "Experts\\PortfolioMeanRev_EA.ex5", "pmr_m30_sweep_top5_rr23.set", {}),
    ("chart07.chr", 134000000000000207, "USTECm", "US Tech 100 Index", 0, 15, 2,
     "SessionRangeBreakout_EA", "Experts\\SessionRangeBreakout_EA.ex5", "srb_ny_ustec_pure_rr22.set", {}),
    ("chart08.chr", 134000000000000208, "US500m", "US 500 Index", 1, 24, 2,
     "ApexMultiRegime_EA", "Experts\\ApexMultiRegime_EA.ex5", "amr_jp225_d1_pure_rr22.set", {}),
    ("chart09.chr", 134000000000000209, "EURUSDm", "Euro vs US Dollar", 1, 1, 5,
     "Dashboard_Bridge_EA", "Experts\\Dashboard_Bridge_EA.ex5", "bridge_default.set", {}),
]

order_lines = []
for fname, cid, sym, desc, ptype, psize, digits, ename, epath, set_name, overrides in specs:
    ex5_path = experts_dir / f"{ename}.ex5"
    if not ex5_path.exists():
        raise FileNotFoundError(f"Missing compiled EA binary: {ex5_path}")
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

for _ in $(seq 1 30); do
    pgrep -fi '[t]erminal64\.exe' >/dev/null 2>&1 && break
    sleep 1
done
echo "==> Lab MT5 restarted with Option B charts + Bridge and AutoTrading enabled."
CONT_EOF
