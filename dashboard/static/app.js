(() => {
  "use strict";

  const state = {
    workspace: localStorage.getItem("tbot_workspace") || "ict",
    workspaces: [],
    live: null,
    overview: null,
    easData: null,
    analytics: null,
    ws: null,
    wsRetryMs: 1000,
    activeTab: "overview",
    tradeSide: "BUY",
    modalResolve: null,
  };

  const $ = (id) => document.getElementById(id);

  function fmtMoney(v, sign = false) {
    if (v === null || v === undefined || Number.isNaN(Number(v))) return "--";
    const n = Number(v);
    const s = Math.abs(n).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    if (n < 0) return `-$${s}`;
    return sign && n > 0 ? `+$${s}` : `$${s}`;
  }

  function pnlClass(v) {
    const n = Number(v || 0);
    return n > 0 ? "pos" : n < 0 ? "neg" : "";
  }

  function esc(str) {
    return String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function showToast(msg, kind = "ok") {
    const el = $("toast");
    el.textContent = msg;
    el.className = `toast ${kind}`;
    clearTimeout(el._timer);
    el._timer = setTimeout(() => el.classList.add("hidden"), 4200);
  }

  function askConfirm(title, body, okLabel = "Confirm", okClass = "btn-primary") {
    return new Promise((resolve) => {
      state.modalResolve = resolve;
      $("modalTitle").textContent = title;
      $("modalBody").textContent = body;
      const okBtn = $("modalOkBtn");
      okBtn.textContent = okLabel;
      okBtn.className = `btn ${okClass}`;
      $("confirmModal").classList.remove("hidden");
    });
  }

  $("modalCancelBtn").addEventListener("click", () => {
    $("confirmModal").classList.add("hidden");
    if (state.modalResolve) state.modalResolve(false);
  });
  $("modalOkBtn").addEventListener("click", () => {
    $("confirmModal").classList.add("hidden");
    if (state.modalResolve) state.modalResolve(true);
  });

  function withWorkspace(url) {
    if (!state.workspace || url.includes("api/auth/")) return url;
    const sep = url.includes("?") ? "&" : "?";
    return `${url}${sep}workspace=${encodeURIComponent(state.workspace)}`;
  }

  async function api(url, opts = {}) {
    const reqUrl = withWorkspace(url);
    const headers = { "X-Requested-With": "TradingDashboard", ...(opts.headers || {}) };
    if (opts.body && typeof opts.body !== "string") {
      headers["Content-Type"] = "application/json";
      opts.body = JSON.stringify(opts.body);
    }
    const res = await fetch(reqUrl, { credentials: "same-origin", ...opts, headers });
    if (res.status === 401 && !reqUrl.includes("api/auth/login")) {
      showLogin();
      throw new Error("Session expired");
    }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.detail || data.message || `HTTP ${res.status}`);
    return data;
  }

  function renderWorkspaces(authData) {
    const list = (authData && authData.workspaces) || [];
    state.workspaces = list;
    const defId = (authData && authData.default_workspace) || (list[0] && list[0].id) || "ict";
    if (!list.some((w) => w.id === state.workspace)) {
      state.workspace = defId;
      localStorage.setItem("tbot_workspace", state.workspace);
    }
    const wrap = $("workspacePills");
    if (!wrap) return;
    if (list.length <= 1) {
      wrap.classList.add("hidden");
      wrap.innerHTML = "";
      return;
    }
    wrap.innerHTML = list.map((w) => `
      <button type="button"
        class="ws-pill ${w.id === state.workspace ? "active" : ""}"
        data-ws="${esc(w.id)}"
        title="${esc(w.description || w.label)}">${esc(w.label)}</button>
    `).join("");
    wrap.classList.remove("hidden");
  }

  function switchWorkspace(wsId) {
    if (!wsId || wsId === state.workspace) return;
    state.workspace = wsId;
    localStorage.setItem("tbot_workspace", wsId);
    document.querySelectorAll(".ws-pill").forEach((b) =>
      b.classList.toggle("active", b.dataset.ws === wsId)
    );
    state.live = null;
    state.overview = null;
    state.easData = null;
    state.analytics = null;
    $("accountMeta").textContent = "Switching portfolio...";
    if ($("sidebarAccountMeta")) $("sidebarAccountMeta").textContent = "Switching portfolio...";
    ["anStrategyFilter", "logMagicFilter"].forEach((id) => {
      const el = $(id);
      if (el) el.innerHTML = `<option value="">All Strategies</option>`;
    });
    if ($("tdSymbol")) $("tdSymbol").innerHTML = "";
    if ($("overviewExportCsvBtn")) $("overviewExportCsvBtn").href = withWorkspace("api/trades/export.csv");
    if (state.ws) { try { state.ws.close(1000, "switch"); } catch (_) {} state.ws = null; }
    connectWebSocket();
    loadOverview();
    if (state.activeTab === "controls") loadEas();
    if (state.activeTab === "analytics") loadAnalytics();
    if (state.activeTab === "logs") {
      if ($("mt5LogFile")) $("mt5LogFile").value = "";
      loadLogs();
    }
  }

  if ($("workspacePills")) {
    $("workspacePills").addEventListener("click", (e) => {
      const btn = e.target.closest("button[data-ws]");
      if (btn) switchWorkspace(btn.dataset.ws);
    });
  }

  // --- AUTH ---
  function showLogin() {
    if (state.ws) { try { state.ws.close(); } catch (_) {} state.ws = null; }
    $("appShell").classList.add("hidden");
    $("loginView").classList.remove("hidden");
  }

  async function showApp(authData) {
    if (!authData) {
      try { authData = await api("api/auth/me"); } catch (_) {}
    }
    renderWorkspaces(authData);
    if ($("overviewExportCsvBtn")) $("overviewExportCsvBtn").href = withWorkspace("api/trades/export.csv");
    $("loginView").classList.add("hidden");
    $("appShell").classList.remove("hidden");
    connectWebSocket();
    loadOverview();
    loadEas();
  }

  $("loginForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    $("loginError").classList.add("hidden");
    $("loginBtn").disabled = true;
    try {
      await api("api/auth/login", {
        method: "POST",
        body: { username: $("loginUser").value.trim(), password: $("loginPass").value },
      });
      $("loginPass").value = "";
      await showApp();
    } catch (err) {
      $("loginError").textContent = err.message;
      $("loginError").classList.remove("hidden");
    } finally {
      $("loginBtn").disabled = false;
    }
  });

  $("logoutBtn").addEventListener("click", async () => {
    try { await api("api/auth/logout", { method: "POST" }); } catch (_) {}
    showLogin();
  });

  // --- NAVIGATION & MOBILE SIDEBAR DRAWER ---
  function openSidebar() {
    const nav = $("mainNav");
    const bd = $("sidebarBackdrop");
    const btn = $("sidebarToggleBtn");
    if (!nav) return;
    nav.classList.add("open");
    if (bd) {
      bd.classList.remove("hidden");
      requestAnimationFrame(() => bd.classList.add("open"));
    }
    if (btn) btn.setAttribute("aria-expanded", "true");
    document.body.classList.add("sidebar-open");
  }

  function closeSidebar() {
    const nav = $("mainNav");
    const bd = $("sidebarBackdrop");
    const btn = $("sidebarToggleBtn");
    if (!nav) return;
    nav.classList.remove("open");
    if (bd) {
      bd.classList.remove("open");
      bd.classList.add("hidden");
    }
    if (btn) btn.setAttribute("aria-expanded", "false");
    document.body.classList.remove("sidebar-open");
  }

  function toggleSidebar() {
    const nav = $("mainNav");
    if (!nav) return;
    if (nav.classList.contains("open")) closeSidebar();
    else openSidebar();
  }

  if ($("sidebarToggleBtn")) $("sidebarToggleBtn").addEventListener("click", toggleSidebar);
  if ($("sidebarCloseBtn")) $("sidebarCloseBtn").addEventListener("click", closeSidebar);
  if ($("sidebarBackdrop")) $("sidebarBackdrop").addEventListener("click", closeSidebar);
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") closeSidebar();
  });

  function switchTab(tab) {
    state.activeTab = tab;
    closeSidebar();
    document.querySelectorAll(".tab-panel").forEach((p) => p.classList.toggle("active", p.id === `tab-${tab}`));
    document.querySelectorAll("[data-tab]").forEach((b) => b.classList.toggle("active", b.dataset.tab === tab));
    if (tab === "overview") loadOverview();
    if (tab === "controls") loadEas();
    if (tab === "analytics") loadAnalytics();
    if (tab === "logs") loadLogs();
  }
  document.querySelectorAll("[data-tab]").forEach((btn) =>
    btn.addEventListener("click", () => switchTab(btn.dataset.tab))
  );

  // --- WEBSOCKET LIVE STREAM ---
  function connectWebSocket() {
    if (state.ws && state.ws.readyState <= 1) return;
    const proto = location.protocol === "https:" ? "wss" : "ws";
    const basePath = location.pathname.endsWith("/") ? location.pathname : `${location.pathname}/`;
    const wsUrl = `${proto}://${location.host}${basePath}ws/live?workspace=${encodeURIComponent(state.workspace || "ict")}`;
    const ws = new WebSocket(wsUrl);
    state.ws = ws;
    ws.onopen = () => { state.wsRetryMs = 1000; };
    ws.onmessage = (ev) => {
      try {
        const msg = JSON.parse(ev.data);
        if (msg.type === "state" && msg.data) {
          if (msg.data.workspace && state.workspace && msg.data.workspace !== state.workspace) return;
          state.live = msg.data;
          renderLiveState(msg.data);
        }
      } catch (_) {}
    };
    ws.onclose = (ev) => {
      if (ev.code === 4401) { showLogin(); return; }
      if (ev.reason === "switch") return;
      setTimeout(connectWebSocket, state.wsRetryMs);
      state.wsRetryMs = Math.min(state.wsRetryMs * 1.5, 10000);
    };
  }

  // --- LIVE STATE RENDERER ---
  function renderLiveState(s) {
    const online = !!s.bridge_online;
    const acc = s.account || {};
    const ctrls = s.controls || {};

    $("bridgeDot").className = `brand-dot ${online ? "" : "offline"}`;
    if ($("sidebarDot")) $("sidebarDot").className = `brand-dot ${online ? "" : "offline"}`;
    $("bridgeBadge").textContent = online ? `BRIDGE: LIVE (${s.bridge_age_sec ?? 0}s)` : "BRIDGE: OFFLINE";
    $("bridgeBadge").className = `badge ${online ? "badge-ok" : "badge-real"}`;
    $("bridgeWarning").classList.toggle("hidden", online);

    if (acc.login) {
      const metaText = `#${acc.login} · ${acc.server || ""} · Algo ${acc.algo_trading ? "ON" : "OFF"}`;
      $("accountMeta").textContent = metaText;
      if ($("sidebarAccountMeta")) $("sidebarAccountMeta").textContent = metaText;
      const isReal = acc.trade_mode === "REAL";
      $("modeBadge").textContent = isReal ? "REAL LIVE" : "DEMO";
      $("modeBadge").className = `badge ${isReal ? "badge-real" : "badge-demo"}`;
      $("tradeDeskGuardBadge").textContent = isReal
        ? (acc.allow_live_manual ? "REAL EXECUTION UNLOCKED" : "REAL LOCKED (DEMO ONLY)")
        : "DEMO EXECUTION READY";
      $("tradeDeskGuardBadge").className = `badge ${isReal ? "badge-real" : "badge-demo"}`;
    }

    const gPaused = !!ctrls.global_paused;
    $("globalStatusBadge").textContent = gPaused ? "GLOBAL PAUSED" : "RUNNING";
    $("globalStatusBadge").className = `badge ${gPaused ? "badge-warn" : "badge-ok"}`;

    if (acc.balance !== undefined) {
      $("kpiBalance").textContent = fmtMoney(acc.balance);
      $("kpiEquity").textContent = `Equity: ${fmtMoney(acc.equity)}`;
      $("kpiFloating").textContent = fmtMoney(acc.profit, true);
      $("kpiFloating").className = `kpi-val mono ${pnlClass(acc.profit)}`;
      $("kpiMargin").textContent = `Free Margin: ${fmtMoney(acc.margin_free)}`;
    }

    renderOpenPositions(s.positions || []);
    renderPendingOrders(s.orders || []);
    renderQuotes(s.quotes || []);
  }

  function renderOpenPositions(positions) {
    $("openPosCount").textContent = String(positions.length);
    const tbody = $("openPosBody");
    if (!positions.length) {
      tbody.innerHTML = `<tr><td colspan="10" class="muted">No open positions</td></tr>`;
      return;
    }
    tbody.innerHTML = positions.map((p) => `
      <tr>
        <td class="mono">#${p.ticket}</td>
        <td>${esc(p.strategy)}</td>
        <td class="mono"><strong>${esc(p.symbol)}</strong></td>
        <td><span class="badge ${p.side === "BUY" ? "badge-ok" : "badge-real"}">${esc(p.side)}</span></td>
        <td class="num mono">${Number(p.volume).toFixed(2)}</td>
        <td class="num mono">${p.open_price} / ${p.current_price}</td>
        <td class="num mono">${p.sl || "--"} / ${p.tp || "--"}</td>
        <td class="num mono ${pnlClass(p.current_r)}">${Number(p.current_r).toFixed(2)}R <span class="muted">(+${Number(p.mfe_r).toFixed(1)} / -${Number(p.mae_r).toFixed(1)})</span></td>
        <td class="num mono ${pnlClass(p.profit)}"><strong>${fmtMoney(p.profit, true)}</strong></td>
        <td>
          <div class="action-group">
            <button class="btn btn-ghost btn-xs" data-act="be" data-tk="${p.ticket}">BE</button>
            <button class="btn btn-warn btn-xs" data-act="half" data-tk="${p.ticket}">50%</button>
            <button class="btn btn-danger btn-xs" data-act="close" data-tk="${p.ticket}">Close</button>
          </div>
        </td>
      </tr>
    `).join("");
  }

  $("openPosBody").addEventListener("click", async (e) => {
    const btn = e.target.closest("button[data-act]");
    if (!btn) return;
    const act = btn.dataset.act;
    const tk = Number(btn.dataset.tk);
    try {
      if (act === "be") {
        const ok = await askConfirm("Move SL to Break-Even", `Move stop loss on position #${tk} to Entry + 0.5 pips?`, "Move to BE");
        if (!ok) return;
        const r = await api(`api/positions/${tk}/be`, { method: "POST", body: { lock_pips: 0.5 } });
        showToast(r.message || "Moved to Break-Even", "ok");
      } else if (act === "half") {
        const ok = await askConfirm("Partial Close (50%)", `Close 50% of position #${tk} at market?`, "Close 50%", "btn-warn");
        if (!ok) return;
        const r = await api(`api/positions/${tk}/close`, { method: "POST", body: { close_pct: 50 } });
        showToast(r.message || "Partial close executed", "ok");
      } else if (act === "close") {
        const ok = await askConfirm("Close Position", `Close 100% of position #${tk} at market?`, "Close Position", "btn-danger");
        if (!ok) return;
        const r = await api(`api/positions/${tk}/close`, { method: "POST", body: { close_pct: 100 } });
        showToast(r.message || "Position closed", "ok");
      }
      loadOverview();
    } catch (err) {
      showToast(err.message, "err");
    }
  });

  function renderPendingOrders(orders) {
    $("pendingOrdCount").textContent = String(orders.length);
    const tbody = $("pendingOrdBody");
    if (!orders.length) {
      tbody.innerHTML = `<tr><td colspan="6" class="muted">No pending orders</td></tr>`;
      return;
    }
    tbody.innerHTML = orders.map((o) => `
      <tr>
        <td class="mono">#${o.ticket}</td>
        <td>${esc(o.strategy)}</td>
        <td class="mono"><strong>${esc(o.symbol)}</strong></td>
        <td class="mono">${esc(o.type.replace("ORDER_TYPE_", ""))}</td>
        <td class="num mono">${o.price}</td>
        <td><button class="btn btn-danger btn-xs" data-cancel-ord="${o.ticket}">Cancel</button></td>
      </tr>
    `).join("");
  }

  $("pendingOrdBody").addEventListener("click", async (e) => {
    const btn = e.target.closest("button[data-cancel-ord]");
    if (!btn) return;
    const tk = Number(btn.dataset.cancelOrd);
    const ok = await askConfirm("Cancel Pending Order", `Delete pending order #${tk}?`, "Cancel Order", "btn-danger");
    if (!ok) return;
    try {
      const r = await api(`api/orders/${tk}/cancel`, { method: "POST" });
      showToast(r.message || "Order canceled", "ok");
    } catch (err) {
      showToast(err.message, "err");
    }
  });

  function renderQuotes(quotes) {
    const sel = $("tdSymbol");
    const prev = sel.value;
    if (quotes.length && sel.options.length !== quotes.length) {
      sel.innerHTML = quotes.map((q) => `<option value="${esc(q.symbol)}">${esc(q.symbol)}</option>`).join("");
      if (prev && quotes.some((q) => q.symbol === prev)) sel.value = prev;
    } else if (!quotes.length && !sel.options.length) {
      ["EURUSDm", "GBPUSDm", "USDJPYm", "USTECm", "US500m", "XAUUSDm"].forEach((sym) => {
        const o = document.createElement("option"); o.value = sym; o.textContent = sym; sel.appendChild(o);
      });
    }

    const tbody = $("quotesBody");
    if (!quotes.length) {
      tbody.innerHTML = `<tr><td colspan="4" class="muted">Waiting for live MT5 quotes...</td></tr>`;
    } else {
      tbody.innerHTML = quotes.map((q) => `
        <tr data-pick-sym="${esc(q.symbol)}">
          <td class="mono"><strong>${esc(q.symbol)}</strong></td>
          <td class="num mono">${q.bid}</td>
          <td class="num mono">${q.ask}</td>
          <td class="num mono muted">${Number(q.spread_pips).toFixed(1)}</td>
        </tr>
      `).join("");
    }
    updateTradeCalc();
  }

  $("quotesBody").addEventListener("click", (e) => {
    const tr = e.target.closest("tr[data-pick-sym]");
    if (!tr) return;
    $("tdSymbol").value = tr.dataset.pickSym;
    updateTradeCalc();
  });

  // --- OVERVIEW LOADER ---
  async function loadOverview() {
    try {
      const days = $("overviewDays").value;
      const data = await api(`api/overview?days=${days}`);
      state.overview = data;
      if (data.state) { state.live = data.state; renderLiveState(data.state); }

      const k = data.analytics.kpis;
      $("kpiNetPnl").textContent = fmtMoney(k.net_pnl, true);
      $("kpiNetPnl").className = `kpi-val mono ${pnlClass(k.net_pnl)}`;
      $("kpiTotalR").textContent = `Total R: ${k.total_r >= 0 ? "+" : ""}${k.total_r}R (${k.total_trades} trades)`;
      $("kpiWinRate").textContent = `${k.win_rate}% (${k.wins}W/${k.losses}L)`;
      $("kpiPF").textContent = `Profit Factor: ${k.profit_factor}`;
      $("kpiExp").textContent = `${fmtMoney(k.expectancy_usd, true)} (${k.expectancy_r >= 0 ? "+" : ""}${k.expectancy_r}R)`;
      $("kpiExp").className = `kpi-val mono ${pnlClass(k.expectancy_usd)}`;
      $("kpiMaxDD").textContent = `Max DD: ${fmtMoney(k.max_dd_usd)} · Max CL: ${k.max_consec_losses}`;
      $("kpiMfeMae").textContent = k.avg_mfe_r !== null ? `+${k.avg_mfe_r}R / -${k.avg_mae_r}R` : "Collecting...";
      $("kpiSlip").textContent = k.avg_slippage_pips !== null ? `Avg Slip: ${k.avg_slippage_pips}p` : `Avg Hold: ${k.avg_hold_min}m`;

      // Populate strategy dropdowns on Analytics & Logs tabs once
      const anSel = $("anStrategyFilter");
      const logSel = $("logMagicFilter");
      if (data.strategies) {
        [anSel, logSel].forEach((sel) => {
          if (sel && sel.options.length <= 1) {
            data.strategies.forEach((st) => {
              const opt = document.createElement("option");
              opt.value = String(st.magic);
              opt.textContent = `${st.label} (${st.magic})`;
              sel.appendChild(opt);
            });
          }
        });
      }

      // Strategy scoreboard
      const sb = $("strategyScoreBody");
      const rows = data.analytics.by_strategy;
      sb.innerHTML = rows.map((r) => `
        <tr>
          <td><strong>${esc(r.label)}</strong> <span class="muted mono">#${r.magic}</span></td>
          <td class="num mono">${r.trades}</td>
          <td class="num mono">${r.win_rate}%</td>
          <td class="num mono">${r.profit_factor}</td>
          <td class="num mono ${pnlClass(r.net_pnl)}"><strong>${fmtMoney(r.net_pnl, true)}</strong></td>
        </tr>
      `).join("");

      // Recent trades
      const rt = $("recentTradesBody");
      if (!data.recent_trades.length) {
        rt.innerHTML = `<tr><td colspan="6" class="muted">No closed trades yet</td></tr>`;
      } else {
        rt.innerHTML = data.recent_trades.slice(0, 20).map((t) => `
          <tr>
            <td class="mono">${esc((t.exit_time || "").slice(5, 16).replace("T", " "))}</td>
            <td>${esc(t.strategy)}</td>
            <td class="mono">${esc(t.symbol)}</td>
            <td class="num mono ${pnlClass(t.realized_r)}">${Number(t.realized_r).toFixed(2)}R</td>
            <td class="num mono muted">${t.mfe_r !== null ? `+${Number(t.mfe_r).toFixed(1)}/-${Number(t.mae_r).toFixed(1)}` : "--"}</td>
            <td class="num mono ${pnlClass(t.net_profit)}"><strong>${fmtMoney(t.net_profit, true)}</strong></td>
          </tr>
        `).join("");
      }

      drawEquityChart(data.analytics.trade_curve, data.equity_curve);
    } catch (err) {
      if (err.message !== "Session expired") showToast(err.message, "err");
    }
  }

  $("overviewDays").addEventListener("change", loadOverview);
  $("refreshOverviewBtn").addEventListener("click", loadOverview);

  // --- EA CONTROLS ---
  async function loadEas() {
    try {
      const data = await api("api/eas");
      state.easData = data;
      const grid = $("eaCardsGrid");
      grid.innerHTML = data.eas.filter((e) => e.controllable).map((ea) => {
        const st = ea.stats || {};
        const statusBadge = ea.paused
          ? `<span class="badge badge-warn">PAUSED</span>`
          : ea.online_charts > 0
            ? `<span class="badge badge-ok">LIVE (${ea.online_charts} chart${ea.online_charts > 1 ? "s" : ""})</span>`
            : `<span class="badge badge-muted">STANDBY</span>`;
        const pills = (ea.instances || []).map((h) =>
          `<span class="chart-pill mono">${esc(h.symbol)} ${esc((h.tf || "").replace("PERIOD_", ""))} · ${esc(h.status)}${h.online ? "" : " (stale)"}</span>`
        ).join("") || `<span class="muted">Not attached to any live chart yet</span>`;
        const btn = ea.individually_paused
          ? `<button class="btn btn-success btn-sm" data-ea-act="resume" data-magic="${ea.magic}">Start / Resume</button>`
          : `<button class="btn btn-warn btn-sm" data-ea-act="pause" data-magic="${ea.magic}">Pause EA</button>`;
        return `
          <div class="ea-card ${ea.paused ? "paused" : ""}">
            <div class="ea-card-top">
              <div>
                <h4>${esc(ea.label)}</h4>
                <div class="ea-meta mono">${esc(ea.family)} · Magic ${ea.magic} · ${esc(ea.default_tf)}</div>
              </div>
              ${statusBadge}
            </div>
            <div class="ea-meta">${esc(ea.regime)}</div>
            <div class="ea-stats-row mono">
              <div><span>Trades</span><strong>${st.trades || 0}</strong></div>
              <div><span>Win Rate</span><strong>${st.win_rate || 0}%</strong></div>
              <div><span>Open</span><strong>${ea.open_positions}</strong></div>
              <div><span>Net P&amp;L</span><strong class="${pnlClass(st.net_pnl)}">${fmtMoney(st.net_pnl || 0, true)}</strong></div>
            </div>
            <div class="ea-charts-list">${pills}</div>
            <div class="toolbar">
              ${btn}
            </div>
          </div>
        `;
      }).join("");
    } catch (err) {
      if (err.message !== "Session expired") showToast(err.message, "err");
    }
  }

  $("eaCardsGrid").addEventListener("click", async (e) => {
    const btn = e.target.closest("button[data-ea-act]");
    if (!btn) return;
    const act = btn.dataset.eaAct;
    const magic = Number(btn.dataset.magic);
    btn.disabled = true;
    try {
      const r = await api(`api/eas/${magic}/${act}`, { method: "POST" });
      showToast(r.message || `EA ${act}d`, "ok");
      await loadEas();
    } catch (err) {
      showToast(err.message, "err");
      btn.disabled = false;
    }
  });

  $("pauseAllBtn").addEventListener("click", async () => {
    const ok = await askConfirm("Pause All EAs", "Block new entries across ALL 9 Expert Advisors? Open trades will continue managing SL/TP/BE/Trail.", "Pause All", "btn-warn");
    if (!ok) return;
    try {
      const r = await api("api/eas/pause-all", { method: "POST" });
      showToast(r.message, "ok");
      loadEas();
    } catch (err) { showToast(err.message, "err"); }
  });

  $("resumeAllBtn").addEventListener("click", async () => {
    try {
      const r = await api("api/eas/resume-all", { method: "POST" });
      showToast(r.message, "ok");
      loadEas();
    } catch (err) { showToast(err.message, "err"); }
  });

  // --- TRADE DESK ---
  function setTradeSide(side) {
    state.tradeSide = side;
    $("sideBuyBtn").classList.toggle("active", side === "BUY");
    $("sideSellBtn").classList.toggle("active", side === "SELL");
    updateTradeCalc();
  }
  $("sideBuyBtn").addEventListener("click", () => setTradeSide("BUY"));
  $("sideSellBtn").addEventListener("click", () => setTradeSide("SELL"));

  $("tdOrderType").addEventListener("change", () => {
    const ot = $("tdOrderType").value;
    $("tdEntryWrap").classList.toggle("hidden", ot === "MARKET");
    if (ot.startsWith("BUY_")) setTradeSide("BUY");
    if (ot.startsWith("SELL_")) setTradeSide("SELL");
    updateTradeCalc();
  });

  $("tdLotMode").addEventListener("change", () => {
    const isRisk = $("tdLotMode").value === "RISK_PCT";
    $("tdRiskWrap").classList.toggle("hidden", !isRisk);
    $("tdLotsWrap").classList.toggle("hidden", isRisk);
    updateTradeCalc();
  });

  ["tdSymbol", "tdRiskPct", "tdLots", "tdSlPips", "tdSlPrice", "tdTpRR", "tdTpPrice", "tdEntryPrice"].forEach((id) => {
    $(id).addEventListener("input", updateTradeCalc);
  });

  function updateTradeCalc() {
    const sym = $("tdSymbol").value;
    const quotes = (state.live && state.live.quotes) || [];
    const q = quotes.find((x) => x.symbol === sym);
    const acc = (state.live && state.live.account) || {};
    const eq = Number(acc.equity || 0);
    if (q) {
      $("selectedQuoteBadge").textContent = `Bid ${q.bid} / Ask ${q.ask} (${Number(q.spread_pips).toFixed(1)}p)`;
    } else {
      $("selectedQuoteBadge").textContent = `${sym || "--"} (waiting quote)`;
    }
    const mode = $("tdLotMode").value;
    const slPips = Number($("tdSlPips").value || 0);
    const tpRR = Number($("tdTpRR").value || 0);
    const riskPct = Number($("tdRiskPct").value || 0);
    const estRisk = eq > 0 ? fmtMoney((eq * riskPct) / 100.0) : "--";
    const summary = mode === "RISK_PCT"
      ? `${state.tradeSide} ${sym} · Risk ${riskPct}% (${estRisk}) · SL ${slPips}p · TP ${tpRR}R`
      : `${state.tradeSide} ${sym} · Fixed ${Number($("tdLots").value).toFixed(2)} lots · SL ${slPips}p · TP ${tpRR}R`;
    $("tradeCalcPreview").textContent = summary;
  }

  $("tradeForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const payload = {
      symbol: $("tdSymbol").value,
      side: state.tradeSide,
      order_type: $("tdOrderType").value,
      lot_mode: $("tdLotMode").value,
      lots: Number($("tdLots").value || 0.01),
      risk_pct: Number($("tdRiskPct").value || 0.5),
      entry_price: Number($("tdEntryPrice").value || 0),
      sl_price: Number($("tdSlPrice").value || 0),
      sl_pips: Number($("tdSlPips").value || 0),
      tp_price: Number($("tdTpPrice").value || 0),
      tp_rr: Number($("tdTpRR").value || 0),
      comment: $("tdComment").value.trim() || "Dash_Manual",
    };
    const ok = await askConfirm(
      "Execute Manual Trade",
      `Send ${payload.order_type} ${payload.side} on ${payload.symbol} (${payload.lot_mode === "RISK_PCT" ? payload.risk_pct + "% risk" : payload.lots + " lots"}) to MT5?`,
      `Send ${payload.side}`,
      payload.side === "BUY" ? "btn-success" : "btn-danger"
    );
    if (!ok) return;
    $("submitTradeBtn").disabled = true;
    try {
      const r = await api("api/trade/place", { method: "POST", body: payload });
      showToast(r.message || "Trade executed", "ok");
      loadOverview();
    } catch (err) {
      showToast(err.message, "err");
    } finally {
      $("submitTradeBtn").disabled = false;
    }
  });

  $("flattenAllBtn").addEventListener("click", async () => {
    const confirmTxt = $("flattenConfirmInput").value.trim();
    if (confirmTxt.toUpperCase() !== "FLATTEN") {
      showToast("Type FLATTEN in the box first to confirm.", "err");
      return;
    }
    const ok = await askConfirm("EMERGENCY FLATTEN ALL", "This will immediately close ALL open positions and cancel ALL pending orders across the account!", "FLATTEN ALL", "btn-danger");
    if (!ok) return;
    try {
      const r = await api("api/emergency/flatten", { method: "POST", body: { confirm: confirmTxt, magic: 0 } });
      $("flattenConfirmInput").value = "";
      showToast(r.message || "Account flattened", "ok");
      loadOverview();
    } catch (err) {
      showToast(err.message, "err");
    }
  });

  // --- ANALYTICS & LEARNING ---
  async function loadAnalytics() {
    try {
      const days = $("anDaysFilter").value;
      const magic = $("anStrategyFilter").value;
      const qs = new URLSearchParams({ days });
      if (magic) qs.set("magic", magic);

      // Keep export links synced with active filters
      if ($("anExportCsvBtn")) $("anExportCsvBtn").href = withWorkspace(`api/trades/export.csv?${qs.toString()}`);
      if ($("anExportJsonlBtn")) $("anExportJsonlBtn").href = withWorkspace(`api/dataset/export.jsonl?${qs.toString()}`);
      if ($("anExportLogsBtn")) $("anExportLogsBtn").href = withWorkspace(`api/logs/export.json?${qs.toString()}`);

      const data = await api(`api/analytics?${qs.toString()}`);
      state.analytics = data.analytics;

      const k = data.analytics.kpis || {};
      const m = data.analytics.management_stats || {};
      if ($("anCaptureVal")) {
        $("anCaptureVal").textContent = m.avg_capture_pct !== null && m.avg_capture_pct !== undefined
          ? `${m.avg_capture_pct}%` : "Collecting...";
        $("anGivebackVal").textContent = m.avg_giveback_r !== null && m.avg_giveback_r !== undefined
          ? `Avg Giveback: ${m.avg_giveback_r}R`
          : "Giveback: --";
        $("anTimingVal").textContent = k.avg_hold_min ? `${k.avg_hold_min}m` : "--";
        $("anSpreadVal").textContent = k.avg_spread_pips !== null && k.avg_spread_pips !== undefined
          ? `Avg Spread: ${k.avg_spread_pips} · Slip: ${k.avg_slippage_pips ?? "--"}`
          : `Avg Slip: ${k.avg_slippage_pips ?? "--"}`;
        $("anMgmtCounts").textContent = `BE ${m.be_moves || 0} · Trail ${m.trail_moves || 0} · PT ${m.partial_tps || 0}`;
        $("anExitCounts").textContent = `Signal Exits: ${m.signal_exits || 0} · EOD: ${m.eod_flattens || 0}`;
        $("anErrorCounts").textContent = `Halts ${m.risk_halts || 0} · Errors ${m.order_errors || 0}`;
        $("anErrorCounts").className = `kpi-val mono ${(m.order_errors || 0) > 0 ? "neg" : ""}`;
        $("anCancelCounts").textContent = `Pending Canceled: ${m.pending_canceled || 0}`;
      }

      const ins = $("insightsList");
      ins.innerHTML = (data.analytics.insights || []).map((i) => `
        <div class="insight-card ${esc(i.level)}">
          <h4>${esc(i.title)}</h4>
          <p>${esc(i.text)}</p>
        </div>
      `).join("");

      const sb = $("symbolBreakBody");
      const syms = data.analytics.by_symbol || [];
      sb.innerHTML = syms.length ? syms.map((r) => `
        <tr>
          <td class="mono"><strong>${esc(r.symbol)}</strong></td>
          <td class="num mono">${r.trades}</td>
          <td class="num mono">${r.win_rate}%</td>
          <td class="num mono ${pnlClass(r.total_r)}">${r.total_r >= 0 ? "+" : ""}${r.total_r}R</td>
          <td class="num mono ${pnlClass(r.net_pnl)}"><strong>${fmtMoney(r.net_pnl, true)}</strong></td>
        </tr>
      `).join("") : `<tr><td colspan="5" class="muted">No closed trades in range</td></tr>`;

      const eb = $("exitReasonBody");
      if (eb) {
        const exits = (data.analytics.by_exit_reason || []).map((r) => ({
          label: `Exit: ${r.reason}`, trades: r.trades, wr: r.win_rate, avgR: r.avg_r, pnl: r.net_pnl,
        }));
        const dirs = (data.analytics.by_direction || []).map((r) => ({
          label: `Side: ${r.side}`, trades: r.trades, wr: r.win_rate, avgR: r.trades ? (r.total_r / r.trades).toFixed(2) : "0.00", pnl: r.net_pnl,
        }));
        const rows = [...exits, ...dirs];
        eb.innerHTML = rows.length ? rows.map((r) => `
          <tr>
            <td class="mono"><strong>${esc(r.label)}</strong></td>
            <td class="num mono">${r.trades}</td>
            <td class="num mono">${r.wr}%</td>
            <td class="num mono ${pnlClass(r.avgR)}">${Number(r.avgR) >= 0 ? "+" : ""}${r.avgR}R</td>
            <td class="num mono ${pnlClass(r.pnl)}"><strong>${fmtMoney(r.pnl, true)}</strong></td>
          </tr>
        `).join("") : `<tr><td colspan="5" class="muted">No closed trades in range</td></tr>`;
      }

      const fb = $("featureAttrBody");
      if (fb) {
        const feats = data.analytics.by_feature || [];
        fb.innerHTML = feats.length ? feats.map((r) => `
          <tr>
            <td class="mono"><strong>${esc(r.tag)}</strong></td>
            <td class="num mono">${r.trades}</td>
            <td class="num mono">${r.win_rate}%</td>
            <td class="num mono ${pnlClass(r.avg_r)}">${r.avg_r >= 0 ? "+" : ""}${r.avg_r}R</td>
            <td class="num mono ${pnlClass(r.net_pnl)}"><strong>${fmtMoney(r.net_pnl, true)}</strong></td>
          </tr>
        `).join("") : `<tr><td colspan="5" class="muted">Populates as EAs open trades with v2 feature telemetry</td></tr>`;
      }

      drawSkipChart(data.analytics.skip_reasons || [], data.analytics.funnel_counts || {});
      drawMfeMaeChart(data.analytics.mfe_mae_points || []);
      drawHourChart(data.analytics.by_hour || []);
    } catch (err) {
      if (err.message !== "Session expired") showToast(err.message, "err");
    }
  }
  $("anStrategyFilter").addEventListener("change", loadAnalytics);
  $("anDaysFilter").addEventListener("change", loadAnalytics);

  // --- LOGS, MT5 NATIVE LOGS & AUDIT ---
  function renderDataChips(dataObj) {
    if (!dataObj || typeof dataObj !== "object") return "";
    const keys = Object.keys(dataObj);
    if (!keys.length) return "";
    const flat = [];
    for (const k of keys) {
      const v = dataObj[k];
      if (v === null || v === undefined || v === "") continue;
      if (typeof v === "object") continue;
      flat.push(`<span class="data-chip">${esc(k)}: <b>${esc(v)}</b></span>`);
      if (flat.length >= 7) break;
    }
    const rawJson = JSON.stringify(dataObj, null, 2);
    return `
      ${flat.length ? `<div class="data-chips">${flat.join("")}</div>` : ""}
      <details class="json-details"><summary>JSON (${keys.length} fields)</summary><pre>${esc(rawJson)}</pre></details>
    `;
  }

  async function loadMt5Logs() {
    try {
      const source = $("mt5LogSource").value;
      const filename = $("mt5LogFile").value;
      const search = $("mt5LogSearch").value.trim();
      const qs = new URLSearchParams({ source, lines: "200" });
      if (filename) qs.set("filename", filename);
      if (search) qs.set("search", search);
      const res = await api(`api/logs/mt5?${qs.toString()}`);

      const fSel = $("mt5LogFile");
      const files = res.files || [];
      fSel.innerHTML = files.length
        ? files.map((f) => `<option value="${esc(f.name)}" ${f.name === res.selected ? "selected" : ""}>${esc(f.name)} (${f.size_kb} KB)</option>`).join("")
        : `<option value="">No .log files found</option>`;

      const out = $("mt5LogOutput");
      if (!res.dir_exists) {
        out.textContent = `MT5 ${source} logs directory not mounted or MT5 has not written logs yet.`;
      } else if (!(res.lines || []).length) {
        out.textContent = `No matching log lines in ${res.selected || "selected file"}.`;
      } else {
        out.textContent = (res.lines || []).join("\n");
      }
    } catch (err) {
      if (err.message !== "Session expired") $("mt5LogOutput").textContent = `Error: ${err.message}`;
    }
  }

  async function loadLogs() {
    try {
      const qs = new URLSearchParams({ limit: "250" });
      if ($("logMagicFilter") && $("logMagicFilter").value) qs.set("magic", $("logMagicFilter").value);
      if ($("logLevelFilter") && $("logLevelFilter").value) qs.set("level", $("logLevelFilter").value);
      if ($("logEventFilter").value) qs.set("event", $("logEventFilter").value);
      if ($("logDaysFilter") && $("logDaysFilter").value) qs.set("days", $("logDaysFilter").value);
      if ($("logSearchInput").value.trim()) qs.set("search", $("logSearchInput").value.trim());

      if ($("logsExportJsonBtn")) $("logsExportJsonBtn").href = withWorkspace(`api/logs/export.json?${qs.toString()}`);

      const [lRes, aRes, hRes] = await Promise.all([
        api(`api/logs?${qs.toString()}`),
        api("api/audit?limit=100"),
        api("api/telemetry/health"),
      ]);

      const hs = $("telemetryHealthStrip");
      if (hs && hRes) {
        const dbC = (hRes.db && hRes.db.counts) || {};
        hs.innerHTML = `
          <span>Bridge: <strong>${hRes.bridge_online ? "ONLINE" : "OFFLINE"}</strong> (v${esc(hRes.bridge_version)})</span>
          <span>EA Heartbeats: <strong>${hRes.heartbeats_online}/${hRes.heartbeats_total}</strong></span>
          <span>Events DB: <strong>${dbC.activity_logs ?? 0}</strong></span>
          <span>Trades DB: <strong>${dbC.trades ?? 0}</strong></span>
          <span>JSONL Files: <strong>${hRes.event_files_count}</strong> (${hRes.event_files_size_kb} KB)</span>
          <span>Parse Errors: <strong class="${hRes.event_parse_errors > 0 ? "neg" : "pos"}">${hRes.event_parse_errors}</strong></span>
          <span>SQLite: <strong>${hRes.db ? hRes.db.db_size_kb : 0} KB</strong></span>
        `;
      }

      const lb = $("activityLogBody");
      const logs = lRes.logs || [];
      lb.innerHTML = logs.length ? logs.map((l) => {
        const lvl = l.severity || l.level || "INFO";
        const lvlCls = (lvl === "ERROR" || lvl === "RISK") ? "badge-real" : lvl === "WARN" ? "badge-warn"
          : (lvl === "TRADE" || lvl === "MANAGE") ? "badge-ok" : lvl === "SIGNAL" ? "badge-demo" : "badge-muted";
        const bCls = l.event.includes("ERROR") || l.event.includes("REJECT") || l.event.includes("CIRCUIT") ? "badge-real"
          : l.event.includes("SKIP") || l.event.includes("PAUSE") || l.event.includes("CANCEL") || l.event.includes("FLATTEN") ? "badge-warn"
          : l.event.includes("TRADE") || l.event.includes("ORDER_FILLED") ? "badge-ok" : "badge-demo";
        return `
          <tr>
            <td>${esc((l.ts_utc || "").slice(5, 19).replace("T", " "))}</td>
            <td><span class="badge ${lvlCls}">${esc(lvl)}</span></td>
            <td><span class="badge ${bCls}">${esc(l.event)}</span></td>
            <td>${esc(l.ea)}</td>
            <td><strong>${esc(l.symbol)}</strong></td>
            <td>${esc(l.direction)}</td>
            <td class="col-reason">
              <div>${esc(l.reason)}</div>
              ${renderDataChips(l.data)}
            </td>
          </tr>
        `;
      }).join("") : `<tr><td colspan="7" class="muted">No structured events match the selected filters.</td></tr>`;

      const ab = $("auditLogBody");
      const aud = aRes.audit || [];
      ab.innerHTML = aud.length ? aud.map((a) => `
        <tr>
          <td>${esc((a.ts_utc || "").slice(5, 19).replace("T", " "))}</td>
          <td>${esc(a.username)}</td>
          <td>${esc(a.ip)}</td>
          <td><strong>${esc(a.action)}</strong></td>
          <td><span class="badge ${a.ok ? "badge-ok" : "badge-real"}">${a.ok ? "OK" : "DENIED"}</span></td>
          <td class="col-detail">${esc(a.detail)}</td>
        </tr>
      `).join("") : `<tr><td colspan="6" class="muted">No audit entries</td></tr>`;

      loadMt5Logs();
    } catch (err) {
      if (err.message !== "Session expired") showToast(err.message, "err");
    }
  }
  $("refreshLogsBtn").addEventListener("click", loadLogs);
  $("logEventFilter").addEventListener("change", loadLogs);
  if ($("logMagicFilter")) $("logMagicFilter").addEventListener("change", loadLogs);
  if ($("logLevelFilter")) $("logLevelFilter").addEventListener("change", loadLogs);
  if ($("logDaysFilter")) $("logDaysFilter").addEventListener("change", loadLogs);
  $("logSearchInput").addEventListener("keydown", (e) => { if (e.key === "Enter") loadLogs(); });
  if ($("mt5LogSource")) $("mt5LogSource").addEventListener("change", () => { $("mt5LogFile").value = ""; loadMt5Logs(); });
  if ($("mt5LogFile")) $("mt5LogFile").addEventListener("change", loadMt5Logs);
  if ($("refreshMt5LogsBtn")) $("refreshMt5LogsBtn").addEventListener("click", loadMt5Logs);
  if ($("mt5LogSearch")) $("mt5LogSearch").addEventListener("keydown", (e) => { if (e.key === "Enter") loadMt5Logs(); });

  // --- ZERO-DEPENDENCY HiDPI CANVAS CHARTS ---
  function prepCanvas(canvasId) {
    const c = $(canvasId);
    if (!c) return null;
    const rect = c.getBoundingClientRect();
    const dpr = window.devicePixelRatio || 1;
    const w = Math.max(260, rect.width || 400);
    const h = Math.max(180, rect.height || 230);
    c.width = Math.round(w * dpr);
    c.height = Math.round(h * dpr);
    const ctx = c.getContext("2d");
    ctx.scale(dpr, dpr);
    ctx.clearRect(0, 0, w, h);
    return { ctx, w, h };
  }

  function drawEmptyChart(ctx, w, h, text) {
    ctx.fillStyle = "#8b9bb4";
    ctx.font = "13px sans-serif";
    ctx.textAlign = "center";
    ctx.fillText(text, w / 2, h / 2);
  }

  function drawEquityChart(tradeCurve, eqSnapshots) {
    const g = prepCanvas("equityChart");
    if (!g) return;
    const { ctx, w, h } = g;
    const pad = { l: w < 380 ? 48 : 56, r: 12, t: 16, b: 28 };
    const useEq = (!tradeCurve || tradeCurve.length < 2) && eqSnapshots && eqSnapshots.length >= 2;
    const pts = useEq ? eqSnapshots.map((p) => p.equity) : (tradeCurve || []).map((p) => p.cum_pnl);
    $("curveSubtitle").textContent = useEq ? "Live Account Equity Snapshots" : `Cumulative Closed P&L (${pts.length} trades)`;

    if (pts.length < 2) {
      drawEmptyChart(ctx, w, h, "Needs 2+ closed trades or equity snapshots to plot curve");
      return;
    }

    const minV = Math.min(...pts, useEq ? Math.min(...pts) : 0);
    const maxV = Math.max(...pts, useEq ? Math.max(...pts) : 0);
    const span = Math.max(maxV - minV, 1);
    const cw = w - pad.l - pad.r;
    const ch = h - pad.t - pad.b;

    const yOf = (v) => pad.t + ch - ((v - minV) / span) * ch;
    const xOf = (i) => pad.l + (i / (pts.length - 1)) * cw;

    // Grid + labels
    ctx.strokeStyle = "rgba(139,155,180,0.16)";
    ctx.fillStyle = "#8b9bb4";
    ctx.font = "11px monospace";
    ctx.textAlign = "right";
    for (let i = 0; i <= 4; i++) {
      const v = minV + (span * i) / 4;
      const y = yOf(v);
      ctx.beginPath(); ctx.moveTo(pad.l, y); ctx.lineTo(w - pad.r, y); ctx.stroke();
      ctx.fillText(fmtMoney(v), pad.l - 6, y + 4);
    }

    // Zero baseline for cumulative PnL
    if (!useEq) {
      const y0 = yOf(0);
      ctx.strokeStyle = "rgba(255,255,255,0.28)";
      ctx.setLineDash([4, 4]);
      ctx.beginPath(); ctx.moveTo(pad.l, y0); ctx.lineTo(w - pad.r, y0); ctx.stroke();
      ctx.setLineDash([]);
    }

    const lastVal = pts[pts.length - 1];
    const col = lastVal >= (useEq ? pts[0] : 0) ? "#10b981" : "#f43f5e";

    // Area fill
    const grad = ctx.createLinearGradient(0, pad.t, 0, pad.t + ch);
    grad.addColorStop(0, lastVal >= (useEq ? pts[0] : 0) ? "rgba(16,185,129,0.28)" : "rgba(244,63,94,0.25)");
    grad.addColorStop(1, "rgba(0,0,0,0)");
    ctx.beginPath();
    pts.forEach((v, i) => (i === 0 ? ctx.moveTo(xOf(i), yOf(v)) : ctx.lineTo(xOf(i), yOf(v))));
    ctx.lineTo(xOf(pts.length - 1), pad.t + ch);
    ctx.lineTo(xOf(0), pad.t + ch);
    ctx.closePath();
    ctx.fillStyle = grad;
    ctx.fill();

    // Line
    ctx.beginPath();
    pts.forEach((v, i) => (i === 0 ? ctx.moveTo(xOf(i), yOf(v)) : ctx.lineTo(xOf(i), yOf(v))));
    ctx.strokeStyle = col;
    ctx.lineWidth = 2.2;
    ctx.stroke();
  }

  function drawSkipChart(skipRows, funnelCounts) {
    const g = prepCanvas("skipChart");
    if (!g) return;
    const { ctx, w, h } = g;
    const rows = [
      { label: "SETUP_ARMED", count: funnelCounts.SETUP_ARMED || 0, color: "#38bdf8" },
      { label: "TRADE_OPENED", count: funnelCounts.TRADE_OPENED || 0, color: "#10b981" },
      ...skipRows.slice(0, 6).map((r) => ({ label: r.reason, count: r.count, color: "#f59e0b" })),
    ].filter((r) => r.count > 0);

    if (!rows.length) {
      drawEmptyChart(ctx, w, h, "Waiting for live EA signal & skip telemetry...");
      return;
    }

    const maxC = Math.max(...rows.map((r) => r.count), 1);
    const padL = Math.min(148, Math.max(92, Math.round(w * 0.42)));
    const padR = 32, padT = 10;
    const maxChars = Math.max(12, Math.floor((padL - 14) / 6.6));
    const rowH = Math.min(28, (h - padT - 10) / rows.length);
    ctx.font = "11px monospace";
    rows.forEach((r, idx) => {
      const y = padT + idx * rowH;
      const bw = Math.max(4, ((w - padL - padR) * r.count) / maxC);
      ctx.fillStyle = "#cbd5e1";
      ctx.textAlign = "right";
      const lbl = r.label.length > maxChars ? `${r.label.slice(0, maxChars - 1)}…` : r.label;
      ctx.fillText(lbl, padL - 8, y + rowH * 0.65);
      ctx.fillStyle = r.color;
      ctx.fillRect(padL, y + 4, bw, Math.max(10, rowH - 10));
      ctx.fillStyle = "#e6edf7";
      ctx.textAlign = "left";
      ctx.fillText(String(r.count), padL + bw + 6, y + rowH * 0.65);
    });
  }

  function drawMfeMaeChart(points) {
    const g = prepCanvas("mfeMaeChart");
    if (!g) return;
    const { ctx, w, h } = g;
    if (!points.length) {
      drawEmptyChart(ctx, w, h, "MFE/MAE excursion points populate as live trades close");
      return;
    }
    const pad = { l: 42, r: 16, t: 16, b: 28 };
    const cw = w - pad.l - pad.r;
    const ch = h - pad.t - pad.b;
    const maxX = Math.max(1.5, ...points.map((p) => p.mae_r));
    const maxY = Math.max(2.5, ...points.map((p) => p.mfe_r));

    ctx.strokeStyle = "rgba(139,155,180,0.2)";
    ctx.beginPath();
    ctx.moveTo(pad.l, pad.t); ctx.lineTo(pad.l, pad.t + ch); ctx.lineTo(pad.l + cw, pad.t + ch);
    ctx.stroke();

    ctx.fillStyle = "#8b9bb4";
    ctx.font = "10.5px monospace";
    ctx.textAlign = "center";
    ctx.fillText(`MAE (Adverse R, 0 -> ${maxX.toFixed(1)}R)`, pad.l + cw / 2, h - 6);
    ctx.textAlign = "left";
    ctx.fillText(`MFE (Favorable R, max ${maxY.toFixed(1)}R)`, pad.l + 4, pad.t + 10);

    points.forEach((p) => {
      const x = pad.l + (Math.min(p.mae_r, maxX) / maxX) * cw;
      const y = pad.t + ch - (Math.min(p.mfe_r, maxY) / maxY) * ch;
      ctx.beginPath();
      ctx.arc(x, y, 4.5, 0, Math.PI * 2);
      ctx.fillStyle = p.net_profit >= 0 ? "rgba(16,185,129,0.85)" : "rgba(244,63,94,0.85)";
      ctx.fill();
    });
  }

  function drawHourChart(byHour) {
    const g = prepCanvas("hourChart");
    if (!g) return;
    const { ctx, w, h } = g;
    const hasData = byHour.some((x) => x.trades > 0);
    if (!hasData) {
      drawEmptyChart(ctx, w, h, "No closed trades yet to break down by UTC hour");
      return;
    }
    const pad = { l: w < 380 ? 38 : 48, r: 10, t: 14, b: 26 };
    const cw = w - pad.l - pad.r;
    const ch = h - pad.t - pad.b;
    const maxAbs = Math.max(10, ...byHour.map((x) => Math.abs(x.net_pnl)));
    const y0 = pad.t + ch / 2;
    const barW = Math.max(3, cw / 24 - 2);

    ctx.strokeStyle = "rgba(139,155,180,0.3)";
    ctx.beginPath(); ctx.moveTo(pad.l, y0); ctx.lineTo(w - pad.r, y0); ctx.stroke();

    byHour.forEach((item, idx) => {
      const x = pad.l + (idx / 24) * cw + 1.5;
      const bh = (item.net_pnl / maxAbs) * (ch / 2 - 4);
      ctx.fillStyle = item.net_pnl >= 0 ? "#10b981" : "#f43f5e";
      if (bh >= 0) ctx.fillRect(x, y0 - bh, barW, bh);
      else ctx.fillRect(x, y0, barW, -bh);
      if (idx % 3 === 0) {
        ctx.fillStyle = "#8b9bb4";
        ctx.font = "10px monospace";
        ctx.textAlign = "center";
        ctx.fillText(String(idx).padStart(2, "0"), x + barW / 2, h - 7);
      }
    });
  }

  window.addEventListener("resize", () => {
    if (window.innerWidth > 900) closeSidebar();
    if (state.overview && state.activeTab === "overview") {
      drawEquityChart(state.overview.analytics.trade_curve, state.overview.equity_curve);
    }
    if (state.analytics && state.activeTab === "analytics") {
      drawSkipChart(state.analytics.skip_reasons || [], state.analytics.funnel_counts || {});
      drawMfeMaeChart(state.analytics.mfe_mae_points || []);
      drawHourChart(state.analytics.by_hour || []);
    }
  });

  // --- BOOTSTRAP ---
  (async function init() {
    try {
      const me = await api("api/auth/me");
      await showApp(me);
    } catch (_) {
      showLogin();
    }
  })();
})();
