/* Universal Position & Closed Trade Inspector Drawer.
 * Opens on clicking any open position, closed trade, or log ticket across the dashboard.
 * Live-updates every 1s via WebSocket when inspecting an open position.
 */
(() => {
  "use strict";
  const CC = window.CC;
  const { $, esc, fmtMoney, fmtNum, fmtR, fmtPct, pnlClass, api, toast } = CC;
  const S = CC.state;
  const css = (n) => getComputedStyle(document.documentElement).getPropertyValue(n).trim();

  const INS = {
    open: false,
    kind: null, // "open" | "closed"
    ticket: null,
    list: [],   // array of tickets/position_ids for Prev/Next stepping
    detail: null,
    loading: false,
    reqSeq: 0,
  };

  function slStatusBadge(st) {
    if (st === "LOCKED_PROFIT") return CC.badge("LOCKED PROFIT", "ok");
    if (st === "BREAKEVEN") return CC.badge("RISK-FREE · BE", "demo");
    if (st === "PROTECTED") return CC.badge("SL PROTECTED", "muted");
    if (st === "UNPROTECTED") return CC.badge("NO SL", "real");
    return "";
  }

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

  function fmtVal(v) {
    if (v === null || v === undefined || v === "") return "--";
    if (typeof v === "boolean") return v ? "Yes" : "No";
    return String(v);
  }

  function renderPriceLadder(d) {
    const isOpen = d.kind === "open";
    const sym = d.symbol;
    const isBuy = String(d.side).toUpperCase() === "BUY";
    const entry = Number(d.entry_price || 0);
    const cur = Number(isOpen ? d.current_price : d.exit_price) || entry;
    const sl = Number(d.sl || 0);
    const initSl = Number(d.initial_sl || sl || 0);
    const tp = Number(d.tp || 0);
    const r = d.risk || {};
    const px = (v) => (v && v > 0 ? CC.fmtPx(sym, v) : "--");

    if (!entry) return "";
    // Map prices onto directional progress axis: negative = adverse, 0 = entry, positive = favorable
    const sgn = isBuy ? 1 : -1;
    const slDelta = sl > 0 ? (sl - entry) * sgn : null;
    const initSlDelta = initSl > 0 ? (initSl - entry) * sgn : null;
    const rawTpDelta = tp > 0 ? (tp - entry) * sgn : null;
    const tpDelta = rawTpDelta !== null && rawTpDelta > 1e-9 ? rawTpDelta : null;
    const curDelta = (cur - entry) * sgn;

    const vals = [0, curDelta];
    if (slDelta !== null) vals.push(slDelta);
    if (initSlDelta !== null) vals.push(initSlDelta);
    if (tpDelta !== null) vals.push(tpDelta);
    const lo = Math.min(...vals, initSlDelta !== null ? initSlDelta : -Math.abs(curDelta || 1) * 0.5);
    const hi = Math.max(...vals, tpDelta !== null ? tpDelta : Math.abs(curDelta || 1) * 1.5);
    const span = (hi - lo) || 1;
    const padLo = lo - span * 0.06;
    const padHi = hi + span * 0.06;
    const totalSpan = padHi - padLo;
    const pct = (v) => Math.max(2, Math.min(98, ((v - padLo) / totalSpan) * 100));

    const pEntry = pct(0);
    const pCur = pct(curDelta);
    const pSl = slDelta !== null ? pct(slDelta) : null;
    const pTp = tpDelta !== null ? pct(tpDelta) : null;

    const prog = r.progress_to_tp_pct;
    const progTxt = prog !== null && prog !== undefined ? `${prog >= 0 ? "+" : ""}${prog.toFixed(0)}% to TP` : "";

    return `
      <div class="ins-card">
        <div class="ins-card-head">
          <h4>Price Ladder &amp; Target Progress</h4>
          <span class="mono sm ${pnlClass(curDelta)}">${esc(progTxt)}</span>
        </div>
        <div class="ladder-track">
          ${pSl !== null && slDelta < 0 ? `<i class="ld-risk" style="left:${pSl.toFixed(1)}%;width:${Math.max(0, pEntry - pSl).toFixed(1)}%"></i>` : ""}
          ${pTp !== null && tpDelta > 0 ? `<i class="ld-reward" style="left:${pEntry.toFixed(1)}%;width:${Math.max(0, pTp - pEntry).toFixed(1)}%"></i>` : ""}
          ${curDelta >= 0
            ? `<i class="ld-fill pos" style="left:${pEntry.toFixed(1)}%;width:${Math.max(0.8, pCur - pEntry).toFixed(1)}%"></i>`
            : `<i class="ld-fill neg" style="left:${pCur.toFixed(1)}%;width:${Math.max(0.8, pEntry - pCur).toFixed(1)}%"></i>`}
          ${pSl !== null ? `<b class="ld-pin sl" style="left:${pSl.toFixed(1)}%" title="SL ${px(sl)}"></b>` : ""}
          <b class="ld-pin entry" style="left:${pEntry.toFixed(1)}%" title="Entry ${px(entry)}"></b>
          ${pTp !== null ? `<b class="ld-pin tp" style="left:${pTp.toFixed(1)}%" title="TP ${px(tp)}"></b>` : ""}
          <b class="ld-pin cur ${curDelta >= 0 ? "pos" : "neg"}" style="left:${pCur.toFixed(1)}%" title="${isOpen ? "Current" : "Exit"} ${px(cur)}"></b>
        </div>
        <div class="ladder-cols mono">
          <div>
            <span class="neg">STOP LOSS</span>
            <b>${px(sl)}</b>
            <small>${r.dist_to_sl_pips != null && isOpen ? `${r.dist_to_sl_pips.toFixed(1)}p away` : r.sl_pips != null ? `${r.sl_pips.toFixed(1)}p from entry` : "No SL"}</small>
          </div>
          <div>
            <span>ENTRY</span>
            <b>${px(entry)}</b>
            <small>${r.move_pips != null ? `${r.move_pips >= 0 ? "+" : ""}${r.move_pips.toFixed(1)}p move` : ""}</small>
          </div>
          <div>
            <span class="${pnlClass(curDelta)}">${isOpen ? "CURRENT" : "EXIT"}</span>
            <b class="${pnlClass(curDelta)}">${px(cur)}</b>
            <small>${isOpen ? fmtR(d.current_r) : fmtR(d.realized_r)}</small>
          </div>
          <div>
            <span class="pos">TAKE PROFIT</span>
            <b>${tpDelta !== null ? px(tp) : "--"}</b>
            <small>${tpDelta !== null ? (r.dist_to_tp_pips != null && isOpen ? `${r.dist_to_tp_pips.toFixed(1)}p to go` : r.tp_pips != null ? `${r.tp_pips.toFixed(1)}p target` : "") : "No TP"}</small>
          </div>
        </div>
      </div>`;
  }

  function renderExcursionStrip(d) {
    if (d.mfe_r == null && d.mae_r == null) return "";
    const mae = Math.max(0, Number(d.mae_r || 0));
    const mfe = Math.max(0, Number(d.mfe_r || 0));
    const curR = Number(d.kind === "open" ? d.current_r : d.realized_r) || 0;
    const lo = Math.min(-1.1, -mae - 0.15, curR - 0.15);
    const hi = Math.max(2.0, mfe + 0.15, curR + 0.15);
    const span = hi - lo || 1;
    const pct = (v) => Math.max(0, Math.min(100, ((v - lo) / span) * 100));
    const z = pct(0), pMae = pct(-mae), pMfe = pct(mfe), pCur = pct(curR);
    const giveback = d.giveback_r != null ? Number(d.giveback_r) : Math.max(0, mfe - curR);
    const showCap = curR > 0 && d.capture_efficiency != null && d.capture_efficiency > 0;
    const ex = d.execution || {};
    return `
      <div class="ins-card">
        <div class="ins-card-head">
          <h4>Excursion (MFE / MAE)</h4>
          <span class="mono sm muted">${showCap ? `Capture ${(d.capture_efficiency * 100).toFixed(0)}% · ` : ""}Giveback ${giveback.toFixed(2)}R</span>
        </div>
        <div class="exc-head mono">
          <span class="neg">MAE -${mae.toFixed(2)}R${d.mae_usd != null ? ` (${fmtMoney(d.mae_usd)})` : ""}</span>
          <span class="${pnlClass(curR)}"><b>${d.kind === "open" ? "Now" : "Exit"} ${fmtR(curR)}</b></span>
          <span class="pos">MFE +${mfe.toFixed(2)}R${d.mfe_usd != null ? ` (${fmtMoney(d.mfe_usd, true)})` : ""}</span>
        </div>
        <div class="exc-track" style="margin-bottom:10px">
          <i class="exc-mae" style="left:${pMae.toFixed(1)}%;width:${Math.max(0, z - pMae).toFixed(1)}%"></i>
          <i class="exc-mfe" style="left:${z.toFixed(1)}%;width:${Math.max(0, pMfe - z).toFixed(1)}%"></i>
          <i class="exc-zero" style="left:${z.toFixed(1)}%" title="Entry (0R)"></i>
          <i class="exc-real ${curR >= 0 ? "pos" : "neg"}" style="left:${pCur.toFixed(1)}%"></i>
        </div>
        ${(ex.max_fav_price || ex.time_to_mfe_sec != null) ? `
          <div class="ins-kv-grid mono">
            <div><span>Peak Favorable Px</span><b>${ex.max_fav_price ? CC.fmtPx(d.symbol, ex.max_fav_price) : "--"}</b></div>
            <div><span>Worst Adverse Px</span><b>${ex.max_adv_price ? CC.fmtPx(d.symbol, ex.max_adv_price) : "--"}</b></div>
            <div><span>Time to MFE</span><b>${ex.time_to_mfe_sec != null ? CC.fmtDur(ex.time_to_mfe_sec) : "--"}</b></div>
            <div><span>Time to MAE</span><b>${ex.time_to_mae_sec != null ? CC.fmtDur(ex.time_to_mae_sec) : "--"}</b></div>
          </div>` : ""}
      </div>`;
  }

  function renderTimeline(events) {
    if (!events || !events.length) {
      return `<div class="ins-card"><div class="ins-card-head"><h4>Lifecycle Timeline</h4></div><div class="muted sm">No structured lifecycle events recorded for this ticket yet.</div></div>`;
    }
    const dotCls = (ev) => (/ERROR|REJECT|CIRCUIT/.test(ev) ? "neg" : /BE|TRAIL|PARTIAL|CLOSED|FILLED|OPENED/.test(ev) ? "pos" : /SKIP|CANCEL/.test(ev) ? "warn" : "info");
    return `
      <div class="ins-card">
        <div class="ins-card-head"><h4>Lifecycle Timeline <span class="count-pill">${events.length}</span></h4><span class="muted sm">Chronological bridge &amp; EA telemetry</span></div>
        <div class="timeline">
          ${events.map((e) => {
            const keys = e.data ? Object.keys(e.data) : [];
            return `<div class="tl-item">
              <i class="tl-dot ${dotCls(e.event)}"></i>
              <div class="tl-body">
                <div class="tl-top">
                  <b>${esc(e.event)}</b>
                  ${e.tf_clean ? `<span class="tf-pill">${esc(e.tf_clean)}</span>` : ""}
                  <span class="mono muted sm" style="margin-left:auto">${esc(CC.fmtDateTime(e.ts_utc, true))}</span>
                </div>
                ${e.reason ? `<div class="tl-reason">${esc(e.reason)}</div>` : ""}
                ${keys.length ? `<details class="json-details"><summary>Payload (${keys.length} fields)</summary><pre>${prettyJsonHtml(e.data)}</pre></details>` : ""}
              </div>
            </div>`;
          }).join("")}
        </div>
      </div>`;
  }

  function drawInspectorTickChart(d) {
    const canvas = $("insTickChart");
    if (!canvas || d.kind !== "open") return;
    const sym = d.symbol;
    const ticks = (CC.hooks.getTicks && CC.hooks.getTicks(sym)) || [];
    const info = S.symInfo[sym] || d.quote;
    const dp = info && Number.isFinite(Number(info.digits)) ? Number(info.digits) : 5;
    const pts = ticks.slice();
    if (pts.length === 1) pts.unshift([pts[0][0] - 1000, pts[0][1]]);
    const hlines = [];
    if (d.tp > 0) hlines.push({ y: d.tp, color: css("--pos"), label: `TP ${Number(d.tp).toFixed(dp)}` });
    if (d.entry_price > 0) hlines.push({ y: d.entry_price, color: css("--accent"), dash: [2, 3], label: `ENTRY ${Number(d.entry_price).toFixed(dp)}` });
    if (d.sl > 0) hlines.push({ y: d.sl, color: css("--neg"), label: `SL ${Number(d.sl).toFixed(dp)}` });
    Charts.line("insTickChart", {
      series: [{ name: `${sym} Bid`, points: pts, color: css("--accent"), fill: true, width: 1.8 }],
      hlines,
      includeHlinesInRange: false,
      yFmt: (v) => Number(v).toFixed(dp),
      xFmt: (v) => new Date(v).toISOString().slice(11, 19),
      tipTitle: (v) => new Date(v).toISOString().slice(11, 19) + " UTC",
      emptyText: "Collecting live ticks…",
    });
  }

  function renderDrawer() {
    const d = INS.detail;
    if (!d) return;
    const isOpen = d.kind === "open";
    const r = d.risk || {};
    const ex = d.execution || {};
    const hb = d.heartbeat || null;
    const px = (v) => (v !== null && v !== undefined && Number(v) !== 0 ? CC.fmtPx(d.symbol, v) : "--");

    // Nav prev/next state
    const idx = INS.list.indexOf(Number(d.ticket));
    const hasNav = INS.list.length > 1 && idx >= 0;
    $("insPrevBtn").disabled = !hasNav || idx <= 0;
    $("insNextBtn").disabled = !hasNav || idx >= INS.list.length - 1;
    $("insNavCounter").textContent = hasNav ? `${idx + 1} / ${INS.list.length}` : "";

    // Header
    const statusPill = isOpen ? slStatusBadge(r.sl_status) : CC.exitBadge(d.exit_reason);
    $("insHeadTitle").innerHTML = `
      <span class="sym ins-sym">${esc(d.symbol)}</span>
      ${CC.sideTag(d.side)}
      ${d.timeframe ? `<span class="tf-pill lg">${esc(d.timeframe)}</span>` : ""}
      ${isOpen ? CC.badge("OPEN", "ok") : CC.badge("CLOSED", "muted")}
      ${statusPill}`;
    $("insHeadSub").innerHTML = `
      <button type="button" class="copy-chip mono" id="insCopyTicket" title="Copy ticket">#${d.ticket} <svg class="ic ic-sm"><use href="#i-copy"/></svg></button>
      <span>${esc(d.strategy_label || d.strategy_raw)}</span>
      <span class="muted mono">#${d.magic}</span>`;

    // Main P&L & Risk Matrix
    const pnlVal = isOpen ? Number(d.profit || 0) : Number(d.net_profit || 0);
    const rVal = isOpen ? Number(d.current_r || 0) : Number(d.realized_r || 0);

    // Card 2: Current Risk at SL (open) OR Net vs Gross/Costs (closed)
    let card2Lbl, card2Val, card2Sub, card2Cls = "";
    const eqSlTxt = r.equity_risk_usd != null ? ` · Eq SL ${fmtMoney(-r.equity_risk_usd)}` : "";
    if (isOpen) {
      if (r.sl_status === "LOCKED_PROFIT") {
        card2Lbl = "Locked at SL";
        card2Val = fmtMoney(r.locked_profit_usd, true);
        card2Sub = `Stop trailed past entry${eqSlTxt}`;
        card2Cls = "pos";
      } else if (r.sl_status === "BREAKEVEN") {
        card2Lbl = "At Risk Now";
        card2Val = "$0.00";
        card2Sub = `Stop at break-even${eqSlTxt}`;
        card2Cls = "pos";
      } else if (r.sl_status === "UNPROTECTED") {
        card2Lbl = "At Risk Now";
        card2Val = "No SL";
        card2Sub = "Set stop loss immediately";
        card2Cls = "neg";
      } else {
        card2Lbl = "At Risk Now (at SL)";
        card2Val = r.current_risk_usd != null ? fmtMoney(-r.current_risk_usd) : "--";
        card2Sub = (r.dist_to_sl_pips != null ? `${r.dist_to_sl_pips.toFixed(1)}p to SL` : "Stop protected") + eqSlTxt;
        card2Cls = "neg";
      }
    } else {
      card2Lbl = "Realized Net / Gross";
      card2Val = fmtMoney(d.net_profit, true);
      const costs = Number(d.commission || 0) + Number(d.swap || 0) + Number(d.fee || 0);
      card2Sub = `Gross ${fmtMoney(d.gross_profit, true)} · Costs ${fmtMoney(costs, true)}`;
      card2Cls = pnlClass(d.net_profit);
    }

    const actionsHtml = isOpen ? `
      <div class="ins-actions">
        <button type="button" class="btn btn-soft-info btn-sm" data-ins-act="mod">Modify SL/TP</button>
        <button type="button" class="btn btn-soft-warn btn-sm" data-ins-act="be">Move to BE</button>
        <button type="button" class="btn btn-soft-warn btn-sm" data-ins-act="half">Close 50%</button>
        <button type="button" class="btn btn-danger btn-sm" data-ins-act="close">Close 100%</button>
        <button type="button" class="btn btn-ghost btn-sm" data-ins-act="desk" style="margin-left:auto">Trade Desk</button>
      </div>` : `
      <div class="ins-actions">
        <button type="button" class="btn btn-ghost btn-sm" data-ins-act="analytics">Strategy Analytics</button>
        <button type="button" class="btn btn-ghost btn-sm" data-ins-act="journal-sym">Symbol Journal</button>
        <button type="button" class="btn btn-ghost btn-sm" data-ins-act="logs">View Logs</button>
      </div>`;

    const featuresEntries = Object.entries(d.features || {}).filter(([, v]) => v !== null && v !== "" && typeof v !== "object");

    const stratRows = [
      ["Strategy", d.strategy_label || d.strategy_raw],
      ["EA Module", d.strategy_raw || "--"],
      ["Magic Number", `#${d.magic}`],
      ["Family", d.family || "--"],
      ["Timeframe", d.timeframe || "--"],
      ["Order Kind", fmtVal(ex.order_kind || ex.deal_reason)],
      ["Regime", d.regime || "--"],
      ["Broker Comment", d.comment || "--"],
      ["Setup Context", d.context_note || "--"],
      ...(hb ? [["Live EA Status", `${hb.status || "--"}${hb.online ? "" : " (stale)"} · ${hb.detail || "Running"}`]] : []),
    ];

    const execRows = [
      ["Position Size", `${Number(d.volume || 0).toFixed(2)} lots`],
      ["Opened (UTC)", CC.fmtDateTime(d.entry_time, true)],
      ...(isOpen ? [["Duration", CC.fmtDur(d.duration_sec)]] : [["Closed (UTC)", CC.fmtDateTime(d.exit_time, true)], ["Duration", CC.fmtDur(d.duration_sec)]]),
      ["Requested Px", px(ex.req_price)],
      ["Fill / Entry Px", px(ex.fill_price || d.entry_price)],
      ["Initial SL", px(d.initial_sl)],
      ["Current / Final SL", px(d.sl)],
      ["Take Profit", px(d.tp)],
      ["Entry Slippage", ex.slippage_pips != null ? `${Number(ex.slippage_pips).toFixed(2)}p${ex.slippage_points != null ? ` (${Number(ex.slippage_points).toFixed(0)} pts)` : ""}` : "--"],
      ["Spread @ Entry", ex.spread_pips != null ? `${Number(ex.spread_pips).toFixed(2)}p` : "--"],
      ...(isOpen && d.quote ? [["Live Spread", `${Number(d.quote.spread_pips).toFixed(1)}p`]] : []),
      ["ATR @ Entry", ex.atr ? Number(ex.atr).toFixed(d.quote ? Number(d.quote.digits) : 5) : "--"],
      ["Swap", fmtMoney(d.swap, true)],
      ...(!isOpen ? [["Commission / Fee", `${fmtMoney(d.commission, true)} / ${fmtMoney(d.fee, true)}`], ["Exit Deals", String(d.out_deals ?? 1)]] : []),
      ["Equity @ Entry", ex.entry_equity ? fmtMoney(ex.entry_equity) : "--"],
      ["Free Margin @ Entry", ex.entry_free_margin ? fmtMoney(ex.entry_free_margin) : "--"],
    ];

    $("insBody").innerHTML = `
      <div class="ins-hero">
        <div class="ins-hero-pnl">
          <span class="kpi-label">${isOpen ? "Floating P&L" : "Closed Net P&L"}</span>
          <div class="ins-hero-val tnum ${pnlClass(pnlVal)}">${fmtMoney(pnlVal, true)}</div>
          <div class="ins-hero-sub mono">
            <b class="${pnlClass(rVal)}">${fmtR(rVal)}</b>
            <i class="dot-sep"></i>
            <span>${r.move_pips != null ? `${r.move_pips >= 0 ? "+" : ""}${r.move_pips.toFixed(1)}p` : "--"}</span>
            <i class="dot-sep"></i>
            <span>${Number(d.volume || 0).toFixed(2)} lots</span>
            <i class="dot-sep"></i>
            <span>Held ${CC.fmtDur(d.duration_sec)}</span>
          </div>
        </div>
      </div>

      ${actionsHtml}

      <div class="ins-kpi-grid">
        <div class="ins-kpi">
          <span>Amount Risked</span>
          <b class="tnum neg">${r.risk_usd != null ? fmtMoney(-r.risk_usd) : "--"}</b>
          <small class="mono">${r.risk_pct != null ? `${r.risk_pct.toFixed(2)}% of equity` : r.sl_pips != null ? `${r.sl_pips.toFixed(1)}p stop` : "--"}</small>
        </div>
        <div class="ins-kpi">
          <span>${card2Lbl}</span>
          <b class="tnum ${card2Cls}">${card2Val}</b>
          <small class="mono">${esc(card2Sub)}</small>
        </div>
        <div class="ins-kpi">
          <span>Expected Profit (TP)</span>
          <b class="tnum pos">${r.expected_profit_usd != null ? fmtMoney(r.expected_profit_usd, true) : "--"}</b>
          <small class="mono">${r.planned_rr != null ? `${r.planned_rr.toFixed(2)}R target` : "--"}${r.expected_profit_pct != null ? ` · +${r.expected_profit_pct.toFixed(2)}%` : ""}</small>
        </div>
        <div class="ins-kpi">
          <span>${isOpen ? "Remaining R:R" : "Planned vs Realized"}</span>
          <b class="tnum">${isOpen ? (r.current_rr_remaining != null ? `1 : ${r.current_rr_remaining.toFixed(2)}` : r.planned_rr != null ? `1 : ${r.planned_rr.toFixed(2)}` : "--") : `${r.planned_rr != null ? r.planned_rr.toFixed(2) + "R" : "--"} → ${fmtR(d.realized_r)}`}</b>
          <small class="mono">${isOpen ? (r.dist_to_tp_pips != null ? `${r.dist_to_tp_pips.toFixed(1)}p to TP` : "No TP set") : (d.exit_reason ? `Exit: ${d.exit_reason}` : "")}</small>
        </div>
      </div>

      ${renderPriceLadder(d)}

      ${isOpen ? `
        <div class="ins-card">
          <div class="ins-card-head"><h4>Live Price Tape</h4><span class="mono sm muted">${esc(d.symbol)} · Live bid with Entry / SL / TP</span></div>
          <div class="chart-wrap" style="height:150px"><canvas id="insTickChart"></canvas></div>
        </div>` : ""}

      ${renderExcursionStrip(d)}

      <div class="ins-card">
        <div class="ins-card-head"><h4>Strategy, Setup &amp; Comments</h4>${INS.loading ? `<span class="muted sm">Syncing telemetry…</span>` : ""}</div>
        <div class="ins-detail-list">
          ${stratRows.map(([k, v]) => `<div><span>${k}</span><b>${esc(v)}</b></div>`).join("")}
        </div>
      </div>

      ${featuresEntries.length ? `
        <div class="ins-card">
          <div class="ins-card-head"><h4>Entry Signals &amp; Indicator Features</h4><span class="muted sm">${featuresEntries.length} captured</span></div>
          <div class="ins-feat-grid mono">
            ${featuresEntries.map(([k, v]) => `<div class="feat-pill"><span>${esc(k)}</span><b>${esc(fmtVal(v))}</b></div>`).join("")}
          </div>
        </div>` : ""}

      <div class="ins-card">
        <div class="ins-card-head"><h4>Execution &amp; Account Context</h4></div>
        <div class="ins-kv-grid mono">
          ${execRows.map(([k, v]) => `<div><span>${k}</span><b>${esc(v)}</b></div>`).join("")}
        </div>
      </div>

      ${renderTimeline(d.events || [])}
    `;

    if (isOpen) requestAnimationFrame(() => drawInspectorTickChart(d));
  }

  function showDrawerShell() {
    INS.open = true;
    $("inspectorBackdrop").classList.add("open");
    $("inspectorDrawer").classList.add("open");
    $("inspectorDrawer").setAttribute("aria-hidden", "false");
    document.body.classList.add("no-scroll");
  }

  function close() {
    if (!INS.open) return;
    INS.open = false;
    INS.ticket = null;
    INS.detail = null;
    Charts.dispose("insTickChart");
    $("inspectorBackdrop").classList.remove("open");
    $("inspectorDrawer").classList.remove("open");
    $("inspectorDrawer").setAttribute("aria-hidden", "true");
    document.body.classList.remove("no-scroll");
  }

  async function openPosition(ticket, list = []) {
    ticket = Number(ticket);
    if (!ticket) return;
    INS.kind = "open";
    INS.ticket = ticket;
    if (list && list.length) INS.list = list.map(Number);
    else if (S.live && S.live.positions) INS.list = S.live.positions.map((p) => Number(p.ticket));

    // Optimistic immediate render from live state
    const livePos = ((S.live && S.live.positions) || []).find((p) => Number(p.ticket) === ticket);
    if (livePos) {
      INS.detail = {
        kind: "open",
        ticket,
        position_id: ticket,
        symbol: livePos.symbol,
        side: livePos.side,
        volume: livePos.volume,
        magic: livePos.magic,
        strategy_raw: livePos.strategy_raw || livePos.strategy,
        strategy_label: livePos.strategy_label || livePos.strategy,
        family: livePos.family || "",
        regime: livePos.regime || "",
        timeframe: livePos.timeframe || "",
        entry_price: livePos.open_price,
        current_price: livePos.current_price,
        sl: livePos.sl,
        initial_sl: livePos.sl,
        tp: livePos.tp,
        entry_time: livePos.open_time,
        entry_epoch: livePos.open_epoch,
        duration_sec: livePos.open_epoch ? Math.max(0, Math.floor(Date.now() / 1000) - Number(livePos.open_epoch)) : 0,
        profit: livePos.profit,
        swap: livePos.swap,
        current_r: livePos.current_r,
        mfe_r: livePos.mfe_r,
        mae_r: livePos.mae_r,
        comment: livePos.comment || "",
        context_note: livePos.comment_display || "",
        risk: {
          risk_usd: livePos.risk_usd,
          risk_pct: livePos.risk_pct,
          current_risk_usd: livePos.current_risk_usd,
          locked_profit_usd: livePos.locked_profit_usd,
          expected_profit_usd: livePos.expected_profit_usd,
          expected_profit_pct: livePos.expected_profit_pct,
          planned_rr: livePos.planned_rr,
          sl_status: livePos.sl_status,
          move_pips: livePos.move_pips,
          dist_to_sl_pips: livePos.dist_to_sl_pips,
          dist_to_tp_pips: livePos.dist_to_tp_pips,
          progress_to_tp_pct: livePos.progress_to_tp_pct,
        },
        execution: {},
        features: {},
        events: [],
      };
      INS.loading = true;
      showDrawerShell();
      renderDrawer();
    } else {
      INS.loading = true;
      showDrawerShell();
      $("insHeadTitle").innerHTML = `<span class="sym">Position #${ticket}</span>`;
      $("insHeadSub").textContent = "Loading telemetry…";
      $("insBody").innerHTML = `<div class="empty-state">Loading comprehensive position details…</div>`;
    }

    const seq = ++INS.reqSeq;
    try {
      const full = await api(`api/positions/${ticket}`);
      if (seq !== INS.reqSeq || !INS.open) return;
      INS.detail = full;
      INS.kind = full.kind;
      INS.loading = false;
      renderDrawer();
    } catch (err) {
      if (seq !== INS.reqSeq) return;
      INS.loading = false;
      if (CC.quiet(err)) toast(err.message, "err");
      if (!INS.detail) close();
    }
  }

  async function openTrade(positionId, list = []) {
    positionId = Number(positionId);
    if (!positionId) return;
    INS.kind = "closed";
    INS.ticket = positionId;
    if (list && list.length) INS.list = list.map(Number);

    INS.loading = true;
    showDrawerShell();
    $("insHeadTitle").innerHTML = `<span class="sym">Trade #${positionId}</span>`;
    $("insHeadSub").textContent = "Loading trade details…";
    $("insBody").innerHTML = `<div class="empty-state">Loading comprehensive trade telemetry…</div>`;

    const seq = ++INS.reqSeq;
    try {
      const full = await api(`api/trades/${positionId}`);
      if (seq !== INS.reqSeq || !INS.open) return;
      INS.detail = full;
      INS.kind = full.kind;
      INS.loading = false;
      renderDrawer();
    } catch (err) {
      if (seq !== INS.reqSeq) return;
      INS.loading = false;
      if (CC.quiet(err)) toast(err.message, "err");
      close();
    }
  }

  function step(delta) {
    if (!INS.open || !INS.list.length) return;
    const idx = INS.list.indexOf(Number(INS.ticket));
    const next = idx + delta;
    if (next < 0 || next >= INS.list.length) return;
    const tk = INS.list[next];
    if (INS.kind === "open") openPosition(tk, INS.list);
    else openTrade(tk, INS.list);
  }

  // Live 1s refresh while inspecting an open position (preserves scroll & expanded <details>)
  function onLiveState(state) {
    if (!INS.open || INS.kind !== "open" || !INS.detail || INS.loading) return;
    const tk = Number(INS.ticket);
    const livePos = (state.positions || []).find((p) => Number(p.ticket) === tk);
    if (!livePos) {
      // Position just closed — transition smoothly to closed trade view!
      openTrade(tk, []);
      return;
    }
    const d = INS.detail;
    const openChanged = d.sl !== livePos.sl || d.tp !== livePos.tp || d.volume !== livePos.volume;
    d.current_price = livePos.current_price;
    d.sl = livePos.sl;
    d.tp = livePos.tp;
    d.volume = livePos.volume;
    d.profit = livePos.profit;
    d.swap = livePos.swap;
    d.current_r = livePos.current_r;
    d.mfe_r = livePos.mfe_r;
    d.mae_r = livePos.mae_r;
    d.duration_sec = d.entry_epoch ? Math.max(0, Math.floor(Date.now() / 1000) - Number(d.entry_epoch)) : d.duration_sec;
    if (d.risk) {
      d.risk.current_risk_usd = livePos.current_risk_usd;
      d.risk.locked_profit_usd = livePos.locked_profit_usd;
      d.risk.expected_profit_usd = livePos.expected_profit_usd;
      d.risk.expected_profit_pct = livePos.expected_profit_pct;
      d.risk.sl_status = livePos.sl_status;
      d.risk.move_pips = livePos.move_pips;
      d.risk.dist_to_sl_pips = livePos.dist_to_sl_pips;
      d.risk.dist_to_tp_pips = livePos.dist_to_tp_pips;
      d.risk.progress_to_tp_pct = livePos.progress_to_tp_pct;
    }
    if (openChanged) {
      openPosition(tk, INS.list);
      return;
    }
    // Avoid re-rendering DOM if user currently opened a <details> JSON payload; still redraw live tick chart
    const hasOpenDetails = !!$("insBody").querySelector("details[open]");
    if (hasOpenDetails) {
      drawInspectorTickChart(d);
    } else {
      const scroll = $("insBody").scrollTop;
      renderDrawer();
      $("insBody").scrollTop = scroll;
    }
  }

  // Event bindings
  $("insCloseBtn").addEventListener("click", close);
  $("inspectorBackdrop").addEventListener("click", close);
  $("insPrevBtn").addEventListener("click", () => step(-1));
  $("insNextBtn").addEventListener("click", () => step(1));

  $("insHeadSub").addEventListener("click", async (e) => {
    const b = e.target.closest("#insCopyTicket");
    if (!b || !INS.ticket) return;
    try {
      await navigator.clipboard.writeText(String(INS.ticket));
      toast(`Ticket #${INS.ticket} copied`, "ok", 1800);
    } catch (_) {}
  });

  $("insBody").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-ins-act]");
    if (!b || !INS.detail) return;
    const act = b.dataset.insAct;
    const d = INS.detail;
    if (["mod", "be", "half", "close"].includes(act)) {
      if (CC.hooks.positionAction) CC.hooks.positionAction(act, Number(d.ticket));
    } else if (act === "desk") {
      close();
      if (CC.hooks.openTicket) CC.hooks.openTicket(d.symbol);
    } else if (act === "analytics") {
      close();
      if (CC.pages.analytics && CC.pages.analytics.openForStrategy) CC.pages.analytics.openForStrategy(d.magic);
    } else if (act === "journal-sym") {
      close();
      if (CC.pages.journal && CC.pages.journal.openWithFilter) CC.pages.journal.openWithFilter({ symbol: d.symbol });
    } else if (act === "logs") {
      close();
      if (CC.pages.logs && CC.pages.logs.openForTicket) CC.pages.logs.openForTicket(d.ticket, d.magic);
    }
  });

  document.addEventListener("keydown", (e) => {
    if (!INS.open) return;
    const typing = /^(INPUT|SELECT|TEXTAREA)$/.test(document.activeElement.tagName);
    if (e.key === "Escape") { close(); return; }
    if (typing || CC.isModalOpen()) return;
    if (e.key === "ArrowLeft" || e.key === "k") step(-1);
    else if (e.key === "ArrowRight" || e.key === "j") step(1);
  });

  window.Inspector = {
    openPosition,
    openTrade,
    onLiveState,
    close,
    isOpen: () => INS.open,
  };
})();
