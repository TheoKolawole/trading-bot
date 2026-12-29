/* Analytics, Journal and Logs pages. Registered on window.CC.pages. */
(() => {
  "use strict";
  const CC = window.CC;
  const { $, esc, fmtMoney, fmtNum, fmtR, fmtPct, pnlClass, api, toast, withWorkspace } = CC;
  const S = CC.state;
  const css = (n) => getComputedStyle(document.documentElement).getPropertyValue(n).trim();

  const WEEKDAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];

  /* ===================================================================== */
  /*  ANALYTICS                                                            */
  /* ===================================================================== */
  const AN = { data: null };

  function renderAnKpis(a) {
    const k = a.kpis || {};
    const m = a.management_stats || {};
    const best = k.best_trade, worst = k.worst_trade;
    const cards = [
      CC.stat("Net P&L", fmtMoney(k.net_pnl, true), `${fmtR(k.total_r, 1)} · ${k.total_trades} trades`, pnlClass(k.net_pnl)),
      CC.stat("Win rate", fmtPct(k.win_rate), `${k.wins}W / ${k.losses}L`),
      CC.stat("Profit factor", fmtNum(k.profit_factor), `${fmtMoney(k.gross_win)} / ${fmtMoney(-k.gross_loss)}`, k.profit_factor >= 1.5 ? "pos" : k.profit_factor < 1 ? "neg" : ""),
      CC.stat("Expectancy", fmtMoney(k.expectancy_usd, true), `${fmtR(k.expectancy_r)} per trade`, pnlClass(k.expectancy_usd)),
      CC.stat("Payoff ratio", fmtNum(k.payoff_ratio), `Win ${fmtMoney(k.avg_win)} · Loss ${fmtMoney(-k.avg_loss)}`),
      CC.stat("Max drawdown", fmtMoney(-k.max_dd_usd), `Recovery factor ${fmtNum(k.recovery_factor)}`, k.max_dd_usd > 0 ? "neg" : ""),
      CC.stat("Sharpe (trade)", fmtNum(k.sharpe), `Streaks: ${k.max_consec_wins ?? 0}W / ${k.max_consec_losses ?? 0}L`),
      CC.stat("Avg win / loss", `${k.avg_win_r != null ? fmtR(k.avg_win_r) : "--"} / ${k.avg_loss_r != null ? fmtR(k.avg_loss_r) : "--"}`, `MFE ${k.avg_mfe_r ?? "--"}R · MAE ${k.avg_mae_r ?? "--"}R`),
      CC.stat("Best / worst", `${best ? fmtMoney(best.net_profit, true, 0) : "--"} / ${worst ? fmtMoney(worst.net_profit, true, 0) : "--"}`, best && worst ? `${esc(best.symbol)} · ${esc(worst.symbol)}` : "--"),
      CC.stat("Avg hold & cost", k.avg_hold_min ? CC.fmtDur(k.avg_hold_min * 60) : "--", `Spread ${k.avg_spread_pips ?? "--"}p · Slip ${k.avg_slippage_pips ?? "--"}p`),
      CC.stat("Winner capture", m.avg_capture_pct != null ? `${m.avg_capture_pct}%` : "--", m.avg_giveback_r != null ? `Giveback ${m.avg_giveback_r}R` : "Collecting…"),
      CC.stat("Mgmt & guards", `${m.be_moves || 0}·${m.trail_moves || 0}·${m.partial_tps || 0}`, `BE·Tr·PT · Halts ${m.risk_halts || 0} · Err ${m.order_errors || 0}`, (m.order_errors || 0) > 0 ? "neg" : ""),
    ];
    $("anKpiRow").innerHTML = cards.join("");
  }

  function renderInsights(list) {
    const icon = { warn: "i-alert", tip: "i-zap", info: "i-activity" };
    $("insightsList").innerHTML = (list || []).map((i) => `
      <div class="insight ${esc(i.level)}">
        <div class="ins-ic"><svg class="ic"><use href="#${icon[i.level] || "i-activity"}"/></svg></div>
        <div><h4>${esc(i.title)}</h4><p>${esc(i.text)}</p></div>
      </div>`).join("");
  }

  function drawAnalyticsCharts(a) {
    const tc = a.trade_curve || [];
    let pts = tc.map((p) => [CC.isoToMs(p.exit_time), p.cum_pnl]);
    let ddp = tc.map((p) => [CC.isoToMs(p.exit_time), -p.dd]);
    if (pts.some((p) => Number.isNaN(p[0]))) {
      pts = tc.map((p, i) => [i + 1, p.cum_pnl]);
      ddp = tc.map((p, i) => [i + 1, -p.dd]);
    }
    const timeAxis = tc.length && !Number.isNaN(CC.isoToMs(tc[0].exit_time));
    const xFmt = timeAxis ? CC.smartTimeFmt(pts[0][0], pts[pts.length - 1][0]) : (v) => `#${Math.round(v)}`;
    Charts.line("anCurveChart", {
      series: [
        { name: "Cumulative P&L", points: pts, step: true, fill: "baseline", color: (p) => (p[p.length - 1][1] >= 0 ? css("--pos") : css("--neg")) },
        { name: "Drawdown", points: ddp, step: true, color: css("--warn"), width: 1.4 },
      ],
      baseline: 0,
      yFmt: (v) => CC.fmtMoneyCompact(v),
      xFmt,
      tipTitle: timeAxis ? (v) => CC.fmtDayTime(v) : (v) => `Trade #${Math.round(v)}`,
    });
    const yFmtMoney = (v) => CC.fmtMoneyCompact(v);
    Charts.bars("rDistChart", {
      items: (a.r_distribution || []).map((b, i, arr) => ({
        label: i === 0 ? "≤-3R" : i === arr.length - 1 ? "4R+" : `${b.lo > 0 ? "+" : ""}${b.lo}R`,
        value: b.count, lo: b.lo, hi: b.hi,
        color: b.hi <= 0 ? css("--neg") : css("--pos"),
      })),
      showZero: false,
      yFmt: (v) => String(Math.round(v)),
      labelEvery: 2,
      emptyText: "R distribution appears after closed trades",
      tipFmt: (it) => `<div class="tip-head">${it.lo}R → ${it.hi}R</div><div class="tip-row"><span>Trades</span><b>${it.value}</b></div>`,
    });
    const hours = a.by_hour || [];
    Charts.bars("hourChart", {
      items: hours.map((h) => ({ label: String(h.hour).padStart(2, "0"), value: h.net_pnl, h })),
      yFmt: yFmtMoney, labelEvery: 3, emptyText: "No closed trades yet to break down by UTC hour",
      tipFmt: (it) => `<div class="tip-head">${it.label}:00 UTC</div>
        <div class="tip-row"><span>Net P&L</span><b>${fmtMoney(it.value, true)}</b></div>
        <div class="tip-row"><span>Trades</span><b>${it.h.trades}</b></div>
        <div class="tip-row"><span>Wins</span><b>${it.h.wins}</b></div>`,
    });
    Charts.bars("weekdayChart", {
      items: (a.by_day || []).map((d) => ({ label: d.day, value: d.net_pnl, d })),
      yFmt: yFmtMoney, labelEvery: 1, maxBar: 54, emptyText: "No closed trades yet",
      tipFmt: (it) => `<div class="tip-head">${esc(it.label)}</div>
        <div class="tip-row"><span>Net P&L</span><b>${fmtMoney(it.value, true)}</b></div>
        <div class="tip-row"><span>Trades</span><b>${it.d.trades}</b></div>
        <div class="tip-row"><span>Win rate</span><b>${it.d.trades ? ((it.d.wins / it.d.trades) * 100).toFixed(0) : 0}%</b></div>`,
    });
    const pos = css("--pos"), neg = css("--neg");
    Charts.scatter("mfeMaeChart", {
      xLabel: "MAE — adverse excursion (R)",
      points: (a.mfe_mae_points || []).map((p) => ({
        x: p.mae_r, y: p.mfe_r, win: p.net_profit >= 0,
        tip: `<div class="tip-head">${esc(p.symbol)} · ${esc(p.strategy)}</div>
          <div class="tip-row"><span>MFE</span><b>+${p.mfe_r}R</b></div>
          <div class="tip-row"><span>MAE</span><b>-${p.mae_r}R</b></div>
          <div class="tip-row"><span>Realized</span><b style="color:${p.net_profit >= 0 ? pos : neg}">${fmtR(p.realized_r)} · ${fmtMoney(p.net_profit, true)}</b></div>`,
      })),
      emptyText: "MFE/MAE excursion points populate as live trades close",
    });
  }

  function renderFunnel(a) {
    const fc = a.funnel_counts || {};
    const rows = [
      { label: "SETUP_ARMED", count: fc.SETUP_ARMED || 0, color: css("--accent") },
      { label: "TRADE_OPENED", count: fc.TRADE_OPENED || 0, color: css("--pos") },
      ...(a.skip_reasons || []).slice(0, 8).map((r) => ({ label: r.reason, count: r.count, color: css("--warn") })),
    ].filter((r) => r.count > 0);
    const el = $("skipFunnel");
    if (!rows.length) { el.innerHTML = `<div class="empty-state"><svg class="ic"><use href="#i-activity"/></svg><div>Waiting for live EA signal &amp; skip telemetry…</div></div>`; return; }
    const max = Math.max(...rows.map((r) => r.count), 1);
    const armed = fc.SETUP_ARMED || 0, opened = fc.TRADE_OPENED || 0;
    const conv = armed > 0 ? `<div class="muted sm" style="margin-bottom:4px">Armed → opened conversion: <b class="mono">${((opened / armed) * 100).toFixed(1)}%</b></div>` : "";
    el.innerHTML = conv + rows.map((r) => `
      <div class="fn-row"><span title="${esc(r.label)}">${esc(r.label)}</span>
      <div class="fn-bar"><i style="width:${Math.max(2, (r.count / max) * 100)}%;background:${r.color}"></i></div><b>${r.count}</b></div>`).join("");
  }

  function renderAnTables(a) {
    const rowsOr = (rows, cols, msg) => (rows.length ? rows.join("") : CC.empty(cols, msg));
    const syms = a.by_symbol || [];
    const maxSym = Math.max(1, ...syms.map((r) => Math.abs(r.net_pnl)));
    $("symbolBreakBody").innerHTML = rowsOr(syms.map((r) => {
      const w = Math.min(100, (Math.abs(r.net_pnl) / maxSym) * 100);
      return `<tr data-an-sym="${esc(r.symbol)}" style="cursor:pointer" title="View ${esc(r.symbol)} trades in Journal">
        <td class="sym">${esc(r.symbol)}</td><td class="num mono">${r.trades}</td><td class="num mono">${r.win_rate}%</td>
        <td class="num mono ${pnlClass(r.total_r)}">${fmtR(r.total_r)}</td>
        <td class="num mono ${pnlClass(r.net_pnl)}"><div class="pnl-bar-wrap"><b>${fmtMoney(r.net_pnl, true)}</b><div class="pnl-bar"><i class="${r.net_pnl >= 0 ? "pos" : "neg"}" style="width:${w.toFixed(1)}%"></i></div></div></td></tr>`;
    }), 5, "No closed trades in range");

    $("monthlyBody").innerHTML = rowsOr((a.monthly || []).slice().reverse().map((r) => `
      <tr><td class="mono">${esc(r.month)}</td><td class="num mono">${r.trades}</td><td class="num mono">${r.trades ? ((r.wins / r.trades) * 100).toFixed(1) : "0.0"}%</td>
      <td class="num mono ${pnlClass(r.total_r)}">${fmtR(r.total_r)}</td><td class="num mono ${pnlClass(r.net_pnl)}"><b>${fmtMoney(r.net_pnl, true)}</b></td></tr>`), 5, "No closed trades in range");

    // Long vs Short visual split bar
    const dirsRaw = a.by_direction || [];
    const buy = dirsRaw.find((d) => d.side === "BUY");
    const sell = dirsRaw.find((d) => d.side === "SELL");
    const dirBar = $("dirSplitBar");
    if (dirBar) {
      const tot = (buy ? buy.trades : 0) + (sell ? sell.trades : 0);
      if (tot > 0) {
        const bp = ((buy ? buy.trades : 0) / tot) * 100;
        const sp = 100 - bp;
        dirBar.innerHTML = `<div class="dir-split-top mono">
          <span class="pos">LONG ${buy ? buy.trades : 0} (${buy ? buy.win_rate + "% WR · " + fmtMoney(buy.net_pnl, true) : "--"})</span>
          <span class="neg">SHORT ${sell ? sell.trades : 0} (${sell ? sell.win_rate + "% WR · " + fmtMoney(sell.net_pnl, true) : "--"})</span>
        </div><div class="dir-split-bar"><i class="buy" style="width:${bp.toFixed(1)}%"></i><i class="sell" style="width:${sp.toFixed(1)}%"></i></div>`;
        dirBar.classList.remove("hidden");
      } else {
        dirBar.innerHTML = "";
        dirBar.classList.add("hidden");
      }
    }

    const exits = (a.by_exit_reason || []).map((r) => ({ label: `Exit · ${r.reason}`, trades: r.trades, wr: r.win_rate, avgR: r.avg_r, pnl: r.net_pnl }));
    const dirs = dirsRaw.map((r) => ({ label: `Side · ${r.side}`, trades: r.trades, wr: r.win_rate, avgR: r.avg_r, pnl: r.net_pnl }));
    $("exitReasonBody").innerHTML = rowsOr([...exits, ...dirs].map((r) => `
      <tr><td class="mono"><b>${esc(r.label)}</b></td><td class="num mono">${r.trades}</td><td class="num mono">${r.wr}%</td>
      <td class="num mono ${pnlClass(r.avgR)}">${fmtR(r.avgR)}</td><td class="num mono ${pnlClass(r.pnl)}"><b>${fmtMoney(r.pnl, true)}</b></td></tr>`), 5, "No closed trades in range");

    $("featureAttrBody").innerHTML = rowsOr((a.by_feature || []).map((r) => `
      <tr><td class="mono"><b>${esc(r.tag)}</b></td><td class="num mono">${r.trades}</td><td class="num mono">${r.win_rate}%</td>
      <td class="num mono ${pnlClass(r.avg_r)}">${fmtR(r.avg_r)}</td><td class="num mono ${pnlClass(r.net_pnl)}"><b>${fmtMoney(r.net_pnl, true)}</b></td></tr>`), 5, "Populates as EAs open trades with v2 feature telemetry");
  }

  function renderWinLossCompare(a) {
    const el = $("winLossCompare");
    if (!el) return;
    const wl = a.win_loss_comparison || {};
    const k = a.kpis || {};
    if (!k.total_trades) {
      el.innerHTML = `<div class="muted sm" style="padding:14px">Closed trade profile comparison appears once trades settle.</div>`;
      return;
    }
    const col = (title, cls, rows) => `<div class="wl-col"><h5 class="${cls}">${title}</h5>${rows.map(([l, v]) => `<div class="wl-row"><span>${l}</span><b>${v}</b></div>`).join("")}</div>`;
    el.innerHTML =
      col(`<span>Winners</span><span>${k.wins} (${fmtPct(k.win_rate)})</span>`, "pos", [
        ["Average Win", fmtMoney(wl.avg_win_usd, true)],
        ["Average R", wl.avg_win_r != null ? fmtR(wl.avg_win_r) : "--"],
        ["Avg Hold Time", wl.avg_win_hold_min ? CC.fmtDur(wl.avg_win_hold_min * 60) : "--"],
        ["Avg Peak MFE / MAE", `${wl.avg_win_mfe_r != null ? "+" + wl.avg_win_mfe_r + "R" : "--"} / ${wl.avg_win_mae_r != null ? "-" + wl.avg_win_mae_r + "R" : "--"}`],
        ["Max Win Streak", `${wl.max_consec_wins ?? 0} in a row`],
      ]) +
      col(`<span>Losers</span><span>${k.losses} (${fmtPct(100 - k.win_rate)})</span>`, "neg", [
        ["Average Loss", fmtMoney(-wl.avg_loss_usd)],
        ["Average R", wl.avg_loss_r != null ? `-${wl.avg_loss_r.toFixed(2)}R` : "--"],
        ["Avg Hold Time", wl.avg_loss_hold_min ? CC.fmtDur(wl.avg_loss_hold_min * 60) : "--"],
        ["Avg MFE / MAE", `${wl.avg_loss_mfe_r != null ? "+" + wl.avg_loss_mfe_r + "R" : "--"} / ${wl.avg_loss_mae_r != null ? "-" + wl.avg_loss_mae_r + "R" : "--"}`],
        ["Max Loss Streak", `${wl.max_consec_losses ?? 0} in a row`],
      ]) +
      col(`<span>Edge Balance</span><span>PF ${fmtNum(k.profit_factor)}</span>`, "", [
        ["Payoff Ratio", `${fmtNum(k.payoff_ratio)} : 1`],
        ["Expectancy", `${fmtMoney(k.expectancy_usd, true)} (${fmtR(k.expectancy_r)})`],
        ["Recovery Factor", fmtNum(k.recovery_factor)],
        ["Best / Worst Trade", `${k.best_trade ? fmtMoney(k.best_trade.net_profit, true, 0) : "--"} / ${k.worst_trade ? fmtMoney(k.worst_trade.net_profit, true, 0) : "--"}`],
        ["Trades / Sharpe", `${k.total_trades} · ${fmtNum(k.sharpe)}`],
      ]);
  }

  AN.load = async () => {
    try {
      const days = $("anDaysFilter").value;
      const magic = $("anStrategyFilter").value;
      const qs = new URLSearchParams({ days });
      if (magic) qs.set("magic", magic);
      $("anExportCsvBtn").href = withWorkspace(`api/trades/export.csv?${qs}`);
      $("anExportJsonlBtn").href = withWorkspace(`api/dataset/export.jsonl?${qs}`);
      $("anExportLogsBtn").href = withWorkspace(`api/logs/export.json?${qs}`);
      const data = await api(`api/analytics?${qs}`);
      AN.data = data.analytics;
      renderInsights(data.analytics.insights);
      renderAnKpis(data.analytics);
      renderWinLossCompare(data.analytics);
      renderAnTables(data.analytics);
      renderFunnel(data.analytics);
      drawAnalyticsCharts(data.analytics);
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  };
  AN.redraw = () => { if (AN.data) { drawAnalyticsCharts(AN.data); renderFunnel(AN.data); } };
  AN.openForStrategy = (magic) => {
    const sel = $("anStrategyFilter");
    if (sel) sel.value = String(magic || "");
    if (CC.hooks.go) CC.hooks.go("analytics");
  };
  $("anStrategyFilter").addEventListener("change", AN.load);
  $("anDaysFilter").addEventListener("change", AN.load);
  $("symbolBreakBody").addEventListener("click", (e) => {
    const tr = e.target.closest("tr[data-an-sym]");
    if (tr) JR.openWithFilter({ symbol: tr.dataset.anSym });
  });
  CC.pages.analytics = AN;

  /* ===================================================================== */
  /*  JOURNAL                                                              */
  /* ===================================================================== */
  const JR = { trades: [], filtered: [], page: 1, size: 25, sort: { key: "exit_epoch", dir: "desc" }, open: new Set(), loaded: false };

  function jrFilter() {
    const q = $("jrSearch").value.trim().toLowerCase();
    const side = $("jrSide").value;
    const res = $("jrResult").value;
    JR.filtered = JR.trades.filter((t) => {
      if (side && t.side !== side) return false;
      if (res === "win" && !(t.net_profit > 0)) return false;
      if (res === "loss" && !(t.net_profit < 0)) return false;
      if (res === "be" && t.net_profit !== 0) return false;
      if (q) {
        const hay = `${t.symbol} ${t.strategy} ${t.position_id} ${t.comment} ${t.exit_reason} ${t.magic}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    JR.filtered = CC.sortBy(JR.filtered, JR.sort.key, JR.sort.dir);
  }

  function ctxChips(t) {
    try {
      const c = JSON.parse(t.context_json || "{}");
      const f = c && typeof c.features === "object" && c.features ? c.features : c;
      return Object.entries(f || {}).filter(([, v]) => v !== null && v !== "" && typeof v !== "object").slice(0, 16)
        .map(([k, v]) => `<span class="data-chip">${esc(k)}: <b>${esc(v)}</b></span>`).join("");
    } catch (_) { return ""; }
  }

  function jrExcursionBar(t) {
    if (t.mfe_r == null && t.mae_r == null) return "";
    const mae = Math.max(0, Number(t.mae_r || 0));
    const mfe = Math.max(0, Number(t.mfe_r || 0));
    const real = Number(t.realized_r || 0);
    const lo = Math.min(-1.2, -mae - 0.15, real - 0.15);
    const hi = Math.max(2.2, mfe + 0.15, real + 0.15);
    const span = hi - lo || 1;
    const pct = (v) => Math.max(0, Math.min(100, ((v - lo) / span) * 100));
    const z = pct(0), pMae = pct(-mae), pMfe = pct(mfe), pReal = pct(real);
    const showCap = real > 0 && t.capture_efficiency != null && t.capture_efficiency > 0;
    return `<div class="exc-wrap">
      <div class="exc-head mono">
        <span class="neg">MAE -${mae.toFixed(2)}R</span>
        <span class="${pnlClass(real)}"><b>Realized ${fmtR(real)}</b>${showCap ? ` (${(t.capture_efficiency * 100).toFixed(0)}% capture)` : ""}</span>
        <span class="pos">MFE +${mfe.toFixed(2)}R</span>
      </div>
      <div class="exc-track">
        <i class="exc-mae" style="left:${pMae.toFixed(1)}%;width:${Math.max(0, z - pMae).toFixed(1)}%"></i>
        <i class="exc-mfe" style="left:${z.toFixed(1)}%;width:${Math.max(0, pMfe - z).toFixed(1)}%"></i>
        <i class="exc-zero" style="left:${z.toFixed(1)}%" title="Entry (0R)"></i>
        <i class="exc-real ${real >= 0 ? "pos" : "neg"}" style="left:${pReal.toFixed(1)}%" title="Exit (${fmtR(real)})"></i>
      </div>
    </div>`;
  }

  function jrDetail(t) {
    const px = (v) => CC.fmtPx(t.symbol, v);
    const kv = (rows) => `<div class="detail-kv">${rows.map(([k, v, c]) => `<div><span>${k}</span><b class="${c || ""}">${esc(v)}</b></div>`).join("")}</div>`;
    const exec = [
      ["Position ID", `#${t.position_id}`], ["Volume", `${Number(t.volume).toFixed(2)} lots`],
      ["Strategy", t.strategy_label || t.strategy], ["Timeframe", t.timeframe || "--"],
      ["Opened", CC.fmtDateTime(t.entry_time, true)], ["Closed", CC.fmtDateTime(t.exit_time, true)],
      ["Entry", px(t.entry_price)], ["Exit", px(t.exit_price)],
      ["Initial SL", px(t.initial_sl || t.sl)], ["Take Profit", px(t.tp)],
    ];
    const pnl = [
      ["Amount Risked", t.risk_usd != null ? fmtMoney(-t.risk_usd) : "--", "neg"],
      ["Expected TP", t.expected_profit_usd != null ? fmtMoney(t.expected_profit_usd, true) : "--", "pos"],
      ["Gross P&L", fmtMoney(t.gross_profit, true), pnlClass(t.gross_profit)],
      ["Net P&L", fmtMoney(t.net_profit, true), pnlClass(t.net_profit)],
      ["Commission", fmtMoney(t.commission, true)], ["Swap / Fee", `${fmtMoney(t.swap, true)} / ${fmtMoney(t.fee, true)}`],
      ["Slippage", t.slippage_pips != null ? `${Number(t.slippage_pips).toFixed(2)}p` : "--"],
      ["Spread @ entry", t.spread_pips != null ? `${Number(t.spread_pips).toFixed(2)}p` : "--"],
    ];
    const meta = [
      ["MFE", t.mfe_r != null ? `+${Number(t.mfe_r).toFixed(2)}R (${fmtMoney(t.mfe_usd, true)})` : "--", "pos"],
      ["MAE", t.mae_r != null ? `-${Number(t.mae_r).toFixed(2)}R (${fmtMoney(t.mae_usd)})` : "--", "neg"],
      ["Capture", t.realized_r > 0 && t.capture_efficiency != null && t.capture_efficiency > 0 ? `${(t.capture_efficiency * 100).toFixed(0)}%` : "--"],
      ["Giveback", t.giveback_r != null ? `${Number(t.giveback_r).toFixed(2)}R` : "--"],
      ["Exit Deals / Reason", `${t.out_deals ?? 1} · ${t.exit_reason || "--"}`], ["Magic", `#${t.magic}`],
      ["Comment", t.comment || "--"],
    ];
    return `${jrExcursionBar(t)}
      <div class="detail-sections">
        <div class="detail-box"><h5>Execution</h5>${kv(exec)}</div>
        <div class="detail-box"><h5>Risk, P&amp;L &amp; Costs</h5>${kv(pnl)}</div>
        <div class="detail-box"><h5>Excursion &amp; Meta</h5>${kv(meta)}</div>
      </div>
      <div style="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-top:10px;flex-wrap:wrap">
        <div class="data-chips" style="margin-top:0">${ctxChips(t)}</div>
        <button type="button" class="btn btn-soft-info btn-sm" data-jr-inspect="${t.position_id}">Open full inspector →</button>
      </div>`;
  }

  function updateJrClearBtn() {
    const dirty = !!($("jrSearch").value.trim() || $("jrStrategy").value || $("jrSymbol").value || $("jrSide").value || $("jrResult").value || $("jrDays").value !== "90");
    if ($("jrClearBtn")) $("jrClearBtn").classList.toggle("hidden", !dirty);
  }

  function jrRender() {
    updateJrClearBtn();
    jrFilter();
    const f = JR.filtered;
    const pages = Math.max(1, Math.ceil(f.length / JR.size));
    JR.page = Math.min(JR.page, pages);
    const slice = f.slice((JR.page - 1) * JR.size, JR.page * JR.size);

    // summary
    const net = f.reduce((s, t) => s + t.net_profit, 0);
    const wins = f.filter((t) => t.net_profit > 0), losses = f.filter((t) => t.net_profit < 0);
    const gw = wins.reduce((s, t) => s + t.net_profit, 0), gl = Math.abs(losses.reduce((s, t) => s + t.net_profit, 0));
    const pf = gl > 0 ? gw / gl : gw > 0 ? 99 : 0;
    const totalR = f.reduce((s, t) => s + (t.realized_r || 0), 0);
    $("jrSummary").innerHTML = [
      ["Trades", f.length, `${wins.length}W / ${losses.length}L`, ""],
      ["Net P&L", fmtMoney(net, true), `${fmtR(totalR, 1)} total`, pnlClass(net)],
      ["Win rate", f.length ? fmtPct((wins.length / f.length) * 100) : "--", `Avg win ${wins.length ? fmtMoney(gw / wins.length) : "--"}`, ""],
      ["Profit factor", fmtNum(pf), `Avg loss ${losses.length ? fmtMoney(-gl / losses.length) : "--"}`, pf >= 1.5 ? "pos" : pf < 1 && f.length ? "neg" : ""],
      ["Avg R", f.length ? fmtR(totalR / f.length) : "--", `Expectancy ${f.length ? fmtMoney(net / f.length, true) : "--"}`, pnlClass(totalR)],
    ].map(([l, v, s, c]) => `<div class="sum-item"><span>${l}</span><b class="${c}">${v}</b><small>${s}</small></div>`).join("");

    const body = $("jrBody");
    if (!slice.length) {
      body.innerHTML = CC.empty(11, JR.loaded ? "No trades match the current filters" : "Loading trades…", "i-journal");
    } else {
      body.innerHTML = slice.map((t) => {
        const open = JR.open.has(t.position_id);
        const mm = t.mfe_r != null ? `+${Number(t.mfe_r).toFixed(1)} / -${Number(t.mae_r ?? 0).toFixed(1)}` : "--";
        return `<tr class="jr-row" data-id="${t.position_id}" style="cursor:pointer">
          <td class="mono">${esc(CC.fmtDateTime(t.exit_time))}</td>
          <td><div class="strat"><div class="strat-top"><span>${esc(t.strategy_label || t.strategy)}</span>${t.timeframe ? `<span class="tf-pill">${esc(t.timeframe)}</span>` : ""}</div><small>#${t.magic}${t.comment ? ` · ${esc(t.comment.slice(0, 18))}` : ""}</small></div></td>
          <td class="sym">${esc(t.symbol)}</td>
          <td>${CC.sideTag(t.side)}</td>
          <td class="num mono">${Number(t.volume).toFixed(2)}</td>
          <td class="num mono">${esc(CC.fmtPx(t.symbol, t.entry_price))} → ${esc(CC.fmtPx(t.symbol, t.exit_price))}</td>
          <td class="num mono ${pnlClass(t.realized_r)}">${fmtR(t.realized_r)}</td>
          <td class="num mono muted">${mm}</td>
          <td class="num mono muted">${CC.fmtDur(t.duration_sec)}</td>
          <td>${CC.exitBadge(t.exit_reason)}</td>
          <td class="num mono ${pnlClass(t.net_profit)}"><b>${fmtMoney(t.net_profit, true)}</b></td></tr>
          ${open ? `<tr class="detail-row" data-detail="${t.position_id}"><td colspan="11">${jrDetail(t)}</td></tr>` : ""}`;
      }).join("");
    }

    const from = f.length ? (JR.page - 1) * JR.size + 1 : 0;
    const to = Math.min(JR.page * JR.size, f.length);
    const nums = [];
    const add = (p) => nums.push(`<button data-pg="${p}" class="${p === JR.page ? "cur" : ""}">${p}</button>`);
    const win = 2;
    for (let p = 1; p <= pages; p++) {
      if (p === 1 || p === pages || Math.abs(p - JR.page) <= win) add(p);
      else if (nums[nums.length - 1] !== "<span>…</span>") nums.push("<span>…</span>");
    }
    $("jrPager").innerHTML = `
      <span>Showing <b class="mono">${from}–${to}</b> of <b class="mono">${f.length}</b></span>
      <span class="pg"><button data-pg="${JR.page - 1}" ${JR.page <= 1 ? "disabled" : ""}>‹ Prev</button>${nums.join("")}<button data-pg="${JR.page + 1}" ${JR.page >= pages ? "disabled" : ""}>Next ›</button></span>
      <span>Rows <select id="jrPageSize" class="select-sm" style="min-width:64px">${[25, 50, 100].map((n) => `<option ${n === JR.size ? "selected" : ""}>${n}</option>`).join("")}</select></span>`;
  }

  JR.load = async () => {
    try {
      const days = $("jrDays").value;
      const qs = new URLSearchParams({ days, limit: "5000" });
      const magic = $("jrStrategy").value;
      const sym = $("jrSymbol").value;
      if (magic) qs.set("magic", magic);
      if (sym) qs.set("symbol", sym);
      $("jrExportBtn").href = withWorkspace(`api/trades/export.csv?${qs}`);
      const data = await api(`api/trades?${qs}`);
      JR.trades = data.trades || [];
      JR.loaded = true;
      if (!magic && data.strategies) CC.fillStrategySelects(data.strategies, ["jrStrategy"]);
      if (!sym) {
        const prev = $("jrSymbol").value;
        const syms = [...new Set(JR.trades.map((t) => t.symbol).filter(Boolean))].sort();
        $("jrSymbol").innerHTML = `<option value="">All symbols</option>` + syms.map((s) => `<option>${esc(s)}</option>`).join("");
        $("jrSymbol").value = prev;
      }
      jrRender();
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  };
  JR.reset = () => { JR.trades = []; JR.loaded = false; JR.page = 1; JR.open.clear(); $("jrSymbol").innerHTML = `<option value="">All symbols</option>`; };
  JR.openWithFilter = ({ magic = "", symbol = "", positionId = null } = {}) => {
    $("jrSearch").value = "";
    $("jrSide").value = "";
    $("jrResult").value = "";
    if (magic !== undefined) $("jrStrategy").value = String(magic || "");
    if (symbol) {
      const sel = $("jrSymbol");
      if (![...sel.options].some((o) => o.value === symbol)) sel.appendChild(new Option(symbol, symbol));
      sel.value = symbol;
    } else $("jrSymbol").value = "";
    JR.open.clear();
    if (positionId) JR.open.add(Number(positionId));
    JR.page = 1;
    if (CC.hooks.go) CC.hooks.go("journal");
  };

  function syncJrDaysSeg() {
    const val = $("jrDays").value;
    CC.qsa("#jrDaysSeg .seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.days === val));
  }
  if ($("jrDaysSeg")) $("jrDaysSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-days]");
    if (!b) return;
    $("jrDays").value = b.dataset.days;
    syncJrDaysSeg();
    JR.page = 1;
    JR.load();
  });

  if ($("jrClearBtn")) $("jrClearBtn").addEventListener("click", () => {
    $("jrSearch").value = ""; $("jrStrategy").value = ""; $("jrSymbol").value = "";
    $("jrSide").value = ""; $("jrResult").value = ""; $("jrDays").value = "90";
    syncJrDaysSeg();
    JR.page = 1; JR.load();
  });

  ["jrStrategy", "jrSymbol", "jrDays"].forEach((id) => $(id).addEventListener("change", () => { JR.page = 1; JR.load(); }));
  ["jrSide", "jrResult"].forEach((id) => $(id).addEventListener("change", () => { JR.page = 1; jrRender(); }));
  $("jrSearch").addEventListener("input", CC.debounce(() => { JR.page = 1; jrRender(); }, 200));
  CC.bindSort($("jrTable"), JR.sort, () => { JR.page = 1; jrRender(); });
  $("jrBody").addEventListener("click", (e) => {
    const insBtn = e.target.closest("button[data-jr-inspect]");
    if (insBtn && window.Inspector) {
      e.stopPropagation();
      const list = JR.filtered.map((t) => Number(t.position_id));
      Inspector.openTrade(Number(insBtn.dataset.jrInspect), list);
      return;
    }
    const tr = e.target.closest("tr.jr-row");
    if (!tr) return;
    const id = Number(tr.dataset.id);
    if (JR.open.has(id)) JR.open.delete(id); else JR.open.add(id);
    jrRender();
  });
  $("jrPager").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-pg]");
    if (!b || b.disabled) return;
    JR.page = Number(b.dataset.pg);
    jrRender();
    $("jrTable").scrollIntoView({ block: "nearest", behavior: "smooth" });
  });
  $("jrPager").addEventListener("change", (e) => {
    if (e.target.id === "jrPageSize") { JR.size = Number(e.target.value); JR.page = 1; jrRender(); }
  });
  CC.pages.journal = JR;

  /* ===================================================================== */
  /*  LOGS & AUDIT                                                         */
  /* ===================================================================== */
  const LG = { level: "", timer: null };

  function prettyJsonHtml(obj) {
    return esc(JSON.stringify(obj, null, 2)).replace(
      /(&quot;[^&]*?&quot;)(\s*:)|(&quot;[^&]*?&quot;)|\b(true|false|null)\b|(-?\d+(?:\.\d+)?)/g,
      (m, k, colon, str, bool, num) => {
        if (k) return `<span class="jk">${k}</span>${colon}`;
        if (str) return `<span class="js">${str}</span>`;
        if (bool) return `<span class="jb">${bool}</span>`;
        if (num) return `<span class="jn">${num}</span>`;
        return m;
      }
    );
  }

  function renderDataChips(dataObj) {
    if (!dataObj || typeof dataObj !== "object") return "";
    const keys = Object.keys(dataObj);
    if (!keys.length) return "";
    const flat = [];
    for (const k of keys) {
      const v = dataObj[k];
      if (v === null || v === undefined || v === "" || typeof v === "object") continue;
      flat.push(`<span class="data-chip">${esc(k)}: <b>${esc(v)}</b></span>`);
      if (flat.length >= 8) break;
    }
    return `${flat.length ? `<div class="data-chips">${flat.join("")}</div>` : ""}
      <details class="json-details"><summary>JSON (${keys.length} fields)</summary><pre>${prettyJsonHtml(dataObj)}</pre></details>`;
  }

  function formatMt5Logs(lines, term) {
    const safeTerm = term ? esc(term.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")) : "";
    const re = safeTerm ? new RegExp(`(${safeTerm})`, "gi") : null;
    return lines.map((line) => {
      let s = esc(line);
      if (re) s = s.replace(re, "<mark>$1</mark>");
      if (/\b(error|failed|fatal|critical|reject)/i.test(line)) return `<span class="ll-err">${s}</span>`;
      if (/\b(warn|timeout|stale|retry)/i.test(line)) return `<span class="ll-warn">${s}</span>`;
      return s;
    }).join("\n");
  }

  LG.loadMt5 = async () => {
    try {
      const source = $("mt5LogSource").value;
      const filename = $("mt5LogFile").value;
      const search = $("mt5LogSearch").value.trim();
      const qs = new URLSearchParams({ source, lines: "200" });
      if (filename) qs.set("filename", filename);
      if (search) qs.set("search", search);
      const res = await api(`api/logs/mt5?${qs}`);
      const files = res.files || [];
      $("mt5LogFile").innerHTML = files.length
        ? files.map((f) => `<option value="${esc(f.name)}" ${f.name === res.selected ? "selected" : ""}>${esc(f.name)} (${f.size_kb} KB)</option>`).join("")
        : `<option value="">No .log files found</option>`;
      const out = $("mt5LogOutput");
      if (!res.dir_exists) out.textContent = `MT5 ${source} logs directory not mounted or MT5 has not written logs yet.`;
      else if (!(res.lines || []).length) out.textContent = `No matching log lines in ${res.selected || "selected file"}.`;
      else { out.innerHTML = formatMt5Logs(res.lines || [], search); out.scrollTop = out.scrollHeight; }
    } catch (err) { if (CC.quiet(err)) $("mt5LogOutput").textContent = `Error: ${err.message}`; }
  };
  if ($("copyMt5LogsBtn")) $("copyMt5LogsBtn").addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText($("mt5LogOutput").textContent || "");
      toast("MT5 logs copied to clipboard", "ok", 2200);
    } catch (_) { toast("Copy not permitted in this browser context", "warn", 2600); }
  });

  const lvlKind = (lvl) => (lvl === "ERROR" || lvl === "RISK" ? "real" : lvl === "WARN" ? "warn" : lvl === "TRADE" || lvl === "MANAGE" ? "ok" : lvl === "SIGNAL" ? "demo" : "muted");
  const evKind = (ev) => (/ERROR|REJECT|CIRCUIT/.test(ev) ? "real" : /SKIP|PAUSE|CANCEL|FLATTEN/.test(ev) ? "warn" : /TRADE|FILLED/.test(ev) ? "ok" : "demo");

  LG.load = async () => {
    try {
      const qs = new URLSearchParams({ limit: "250" });
      if ($("logMagicFilter").value) qs.set("magic", $("logMagicFilter").value);
      if (LG.level) qs.set("level", LG.level);
      if ($("logEventFilter").value) qs.set("event", $("logEventFilter").value);
      if ($("logDaysFilter").value) qs.set("days", $("logDaysFilter").value);
      const search = $("logSearchInput").value.trim();
      if (search) qs.set("search", search);
      $("logsExportJsonBtn").href = withWorkspace(`api/logs/export.json?${qs}`);

      const [lRes, aRes, hRes] = await Promise.all([api(`api/logs?${qs}`), api("api/audit?limit=100"), api("api/telemetry/health")]);

      const dbC = (hRes.db && hRes.db.counts) || {};
      const items = [
        ["Bridge", `<i class="status-dot ${hRes.bridge_online ? "" : "offline"}"></i>${hRes.bridge_online ? "Online" : "Offline"}`, `v${esc(hRes.bridge_version ?? "--")}`],
        ["EA heartbeats", `${hRes.heartbeats_online}/${hRes.heartbeats_total}`, "online / total"],
        ["Events in DB", (dbC.activity_logs ?? 0).toLocaleString(), "activity rows"],
        ["Trades in DB", (dbC.trades ?? 0).toLocaleString(), "closed positions"],
        ["JSONL files", `${hRes.event_files_count}`, `${hRes.event_files_size_kb} KB`],
        ["Parse errors", `<span class="${hRes.event_parse_errors > 0 ? "neg" : "pos"}">${hRes.event_parse_errors}</span>`, "malformed lines"],
        ["SQLite", `${hRes.db ? hRes.db.db_size_kb : 0} KB`, "database size"],
      ];
      $("telemetryHealthStrip").innerHTML = items.map(([l, v]) => `<div class="health-item"><span>${l}</span><b>${v}</b></div>`).join("");

      const logs = lRes.logs || [];
      $("logCount").textContent = String(logs.length);
      $("activityLogBody").innerHTML = logs.length ? logs.map((l) => {
        const lvl = l.severity || l.level || "INFO";
        const tf = l.tf ? String(l.tf).replace("PERIOD_", "") : "";
        const tkPill = l.ticket ? `<button type="button" class="copy-chip mono" data-log-tk="${l.ticket}" title="Inspect ticket #${l.ticket}">#${l.ticket}</button>` : "";
        return `<tr>
          <td class="time">${esc((l.ts_utc || "").slice(5, 19).replace("T", " "))}</td>
          <td>${CC.badge(lvl, lvlKind(lvl))}</td>
          <td>${CC.badge(l.event, evKind(l.event))}</td>
          <td><div class="strat"><div class="strat-top"><span>${esc(l.ea)}</span>${tf ? `<span class="tf-pill">${esc(tf)}</span>` : ""}</div>${tkPill ? `<div style="margin-top:3px">${tkPill}</div>` : ""}</div></td>
          <td class="sym">${esc(l.symbol)}</td><td>${esc(l.direction)}</td>
          <td class="wrap-cell"><div>${esc(l.reason)}</div>${renderDataChips(l.data)}</td></tr>`;
      }).join("") : CC.empty(7, "No structured events match the selected filters", "i-logs");

      const aud = aRes.audit || [];
      $("auditLogBody").innerHTML = aud.length ? aud.map((a) => `
        <tr><td class="time">${esc((a.ts_utc || "").slice(5, 19).replace("T", " "))}</td><td>${esc(a.username)}</td><td class="mono">${esc(a.ip)}</td>
        <td><b>${esc(a.action)}</b></td><td>${CC.badge(a.ok ? "OK" : "DENIED", a.ok ? "ok" : "real")}</td><td class="wrap-cell">${esc(a.detail)}</td></tr>`).join("")
        : CC.empty(6, "No audit entries", "i-shield");
      LG.loadMt5();
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  };

  const setAuto = (on) => {
    clearInterval(LG.timer);
    LG.timer = on ? setInterval(() => { if (!document.hidden && S.activeTab === "logs") LG.load(); }, 10000) : null;
  };
  $("logsAutoRefresh").addEventListener("change", (e) => setAuto(e.target.checked));
  $("refreshLogsBtn").addEventListener("click", LG.load);
  ["logEventFilter", "logMagicFilter", "logDaysFilter"].forEach((id) => $(id).addEventListener("change", LG.load));
  $("logSearchInput").addEventListener("input", CC.debounce(LG.load, 400));
  $("logLevelSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-lvl]");
    if (!b) return;
    LG.level = b.dataset.lvl;
    CC.qsa(".seg-btn", $("logLevelSeg")).forEach((x) => x.classList.toggle("active", x === b));
    LG.load();
  });
  $("mt5LogSource").addEventListener("change", () => { $("mt5LogFile").innerHTML = ""; LG.loadMt5(); });
  $("mt5LogFile").addEventListener("change", LG.loadMt5);
  $("refreshMt5LogsBtn").addEventListener("click", LG.loadMt5);
  $("mt5LogSearch").addEventListener("input", CC.debounce(LG.loadMt5, 400));
  $("activityLogBody").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-log-tk]");
    if (b && window.Inspector) Inspector.openPosition(Number(b.dataset.logTk), []);
  });
  LG.openForTicket = (ticket, magic) => {
    $("logSearchInput").value = String(ticket || "");
    if ($("logMagicFilter") && magic) $("logMagicFilter").value = String(magic);
    if (CC.hooks.go) CC.hooks.go("logs");
  };
  LG.reset = () => { $("mt5LogFile").innerHTML = ""; };
  CC.pages.logs = LG;
})();
