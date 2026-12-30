/* Command Center shell: auth, routing, live stream, Overview, Strategies, Trade Desk, command palette. */
(() => {
  "use strict";
  const CC = window.CC;
  const { $, esc, fmtMoney, fmtNum, fmtR, fmtPct, pnlClass, api, toast } = CC;
  const S = CC.state;
  const css = (n) => getComputedStyle(document.documentElement).getPropertyValue(n).trim();

  const TABS = {
    overview: { title: "Overview", icon: "i-overview" },
    trade: { title: "Trade Desk", icon: "i-trade" },
    controls: { title: "Strategies", icon: "i-controls" },
    analytics: { title: "Analytics", icon: "i-analytics" },
    journal: { title: "Journal", icon: "i-journal" },
    logs: { title: "Logs & Audit", icon: "i-logs" },
  };
  const TAB_ORDER = ["overview", "trade", "controls", "analytics", "journal", "logs"];

  const ui = {
    eqMode: localStorage.getItem("cc_eqmode") || "equity",
    days: Number(localStorage.getItem("cc_days")) || 90,
    posSort: { key: "profit", dir: "desc" },
    wsOpen: false,
    wsRetryMs: 1000,
    ws: null,
    prevBid: {},
    ticks: {},
    tradeSide: "BUY",
    orderKind: "MARKET",
    ea: { data: null, filter: "all", search: "", spark: {}, sparkTs: 0, html: "" },
    cal: { ts: 0, ws: "", data: null },
    last: { overview: 0, eas: 0 },
    lastCtrlSig: "",
    lastTitle: "",
  };

  const setText = (id, text, cls) => {
    const el = $(id);
    if (!el) return;
    if (el.textContent !== text) el.textContent = text;
    if (cls !== undefined && el.dataset.cls !== cls) {
      if (el.dataset.cls) el.classList.remove(...el.dataset.cls.split(" ").filter(Boolean));
      if (cls) el.classList.add(...cls.split(" ").filter(Boolean));
      el.dataset.cls = cls;
    }
  };

  /* =================================================================== */
  /*  THEME / DENSITY / SIDEBAR                                           */
  /* =================================================================== */
  function applyTheme(t) {
    document.documentElement.dataset.theme = t;
    localStorage.setItem("cc_theme", t);
    $("themeBtn").innerHTML = `<svg class="ic"><use href="#i-${t === "dark" ? "sun" : "moon"}"/></svg>`;
    const m = document.querySelector('meta[name="theme-color"]');
    if (m) m.setAttribute("content", t === "dark" ? "#090b10" : "#f5f6f9");
    requestAnimationFrame(() => {
      if (S.overview) drawOverviewCharts();
      if (S.activeTab === "trade") drawTickChart();
      if (CC.pages.analytics.redraw) CC.pages.analytics.redraw();
      if (ui.cal.data) renderCalendar(ui.cal.data);
      if (ui.ea.data) renderEas();
      Charts.redrawAll();
    });
  }
  const toggleTheme = () => applyTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark");
  $("themeBtn").addEventListener("click", toggleTheme);
  applyTheme(document.documentElement.dataset.theme || "dark");

  $("densityBtn").addEventListener("click", toggleDensity);
  function toggleDensity() {
    const next = document.documentElement.dataset.density === "compact" ? "comfortable" : "compact";
    document.documentElement.dataset.density = next;
    localStorage.setItem("cc_density", next);
    toast(`${next === "compact" ? "Compact" : "Comfortable"} density`, "ok", 1800);
    Charts.redrawAll();
  }

  function setCollapsed(on) {
    document.documentElement.classList.remove("sb-pre");
    document.body.classList.toggle("sb-collapsed", on);
    localStorage.setItem("cc_sb", on ? "1" : "0");
    setTimeout(() => Charts.redrawAll(), 260);
  }
  if (localStorage.getItem("cc_sb") === "1") {
    document.body.classList.add("sb-collapsed");
    document.documentElement.classList.remove("sb-pre");
  }
  $("sbCollapseBtn").addEventListener("click", () => setCollapsed(!document.body.classList.contains("sb-collapsed")));

  function openSidebar() {
    $("mainNav").classList.add("open");
    $("sidebarBackdrop").classList.add("open");
    $("sidebarToggleBtn").setAttribute("aria-expanded", "true");
    document.body.classList.add("no-scroll");
  }
  function closeSidebar() {
    $("mainNav").classList.remove("open");
    $("sidebarBackdrop").classList.remove("open");
    $("sidebarToggleBtn").setAttribute("aria-expanded", "false");
    document.body.classList.remove("no-scroll");
  }
  $("sidebarToggleBtn").addEventListener("click", () => ($("mainNav").classList.contains("open") ? closeSidebar() : openSidebar()));
  $("sidebarCloseBtn").addEventListener("click", closeSidebar);
  $("sidebarBackdrop").addEventListener("click", closeSidebar);
  $("mnavMore").addEventListener("click", openSidebar);

  /* =================================================================== */
  /*  AUTH                                                                */
  /* =================================================================== */
  function showLogin() {
    if (ui.ws) { try { ui.ws.close(); } catch (_) {} ui.ws = null; }
    ui.wsOpen = false;
    $("appShell").classList.add("hidden");
    $("loginView").classList.remove("hidden");
    setTimeout(() => $("loginUser").focus(), 50);
  }
  CC.hooks.onUnauthorized = showLogin;

  async function showApp(authData) {
    if (!authData) { try { authData = await api("api/auth/me"); } catch (_) {} }
    renderWorkspaces(authData);
    $("overviewExportCsvBtn").href = CC.withWorkspace("api/trades/export.csv");
    $("loginView").classList.add("hidden");
    $("appShell").classList.remove("hidden");
    connectWebSocket();
    route();
  }

  $("loginForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    $("loginError").classList.add("hidden");
    $("loginBtn").disabled = true;
    $("loginBtn").querySelector(".spinner").classList.remove("hidden");
    try {
      await api("api/auth/login", { method: "POST", body: { username: $("loginUser").value.trim(), password: $("loginPass").value } });
      $("loginPass").value = "";
      await showApp();
    } catch (err) {
      $("loginError").textContent = err.message;
      $("loginError").classList.remove("hidden");
    } finally {
      $("loginBtn").disabled = false;
      $("loginBtn").querySelector(".spinner").classList.add("hidden");
    }
  });
  $("togglePass").addEventListener("click", () => {
    const p = $("loginPass");
    const show = p.type === "password";
    p.type = show ? "text" : "password";
    $("togglePass").innerHTML = `<svg class="ic"><use href="#i-${show ? "eye-off" : "eye"}"/></svg>`;
  });
  $("loginPass").addEventListener("keyup", (e) => $("capsHint").classList.toggle("hidden", !(e.getModifierState && e.getModifierState("CapsLock"))));
  $("logoutBtn").addEventListener("click", async () => {
    try { await api("api/auth/logout", { method: "POST" }); } catch (_) {}
    showLogin();
  });

  /* =================================================================== */
  /*  WORKSPACES                                                          */
  /* =================================================================== */
  function renderWorkspaces(authData) {
    const list = (authData && authData.workspaces) || [];
    S.workspaces = list;
    const def = (authData && authData.default_workspace) || (list[0] && list[0].id) || "ict";
    if (!list.some((w) => w.id === S.workspace)) {
      S.workspace = def;
      localStorage.setItem("tbot_workspace", S.workspace);
    }
    const html = list.map((w) => `<button type="button" class="seg-btn ${w.id === S.workspace ? "active" : ""}" data-ws="${esc(w.id)}" title="${esc(w.description || w.label)}">${esc(w.label)}</button>`).join("");
    const multi = list.length > 1;
    [$("sbWsWrap"), $("mobileWsBar")].forEach((el) => el && el.classList.toggle("hidden", !multi));
    [$("workspacePills"), $("mobileWorkspacePills")].forEach((el) => { if (el) el.innerHTML = multi ? html : ""; });
  }
  [$("workspacePills"), $("mobileWorkspacePills")].forEach((el) => {
    if (el) el.addEventListener("click", (e) => {
      const b = e.target.closest("button[data-ws]");
      if (b) switchWorkspace(b.dataset.ws);
    });
  });

  function switchWorkspace(id) {
    if (!id || id === S.workspace) return;
    S.workspace = id;
    localStorage.setItem("tbot_workspace", id);
    CC.qsa("#workspacePills .seg-btn, #mobileWorkspacePills .seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.ws === id));
    S.live = null; S.overview = null; S.symInfo = {};
    ui.ea.data = null; ui.ea.spark = {}; ui.ea.sparkTs = 0; ui.ea.html = "";
    ui.cal = { ts: 0, ws: "", data: null };
    ui.prevBid = {}; ui.ticks = {};
    $("tickerStrip").dataset.sig = "";
    $("tickerStrip").innerHTML = `<span class="ticker-empty">Switching portfolio…</span>`;
    $("accountMeta").textContent = "Switching portfolio…";
    $("sidebarAccountMeta").textContent = "Switching portfolio…";
    ["anStrategyFilter", "logMagicFilter", "jrStrategy"].forEach((sid) => ($(sid).innerHTML = `<option value="">All strategies</option>`));
    $("tdSymbol").innerHTML = "";
    $("tdSymbol").dataset.sig = "";
    ui.lastCtrlSig = "";
    $("overviewExportCsvBtn").href = CC.withWorkspace("api/trades/export.csv");
    if ($("eaSummary")) $("eaSummary").innerHTML = "";
    if ($("eaCardsGrid")) $("eaCardsGrid").innerHTML = "";
    if ($("telemetryHealthStrip")) $("telemetryHealthStrip").innerHTML = "";
    if ($("activityLogBody")) $("activityLogBody").innerHTML = "";
    if ($("auditLogBody")) $("auditLogBody").innerHTML = "";
    CC.pages.journal.reset();
    CC.pages.logs.reset();
    if (ui.ws) { try { ui.ws.close(1000, "switch"); } catch (_) {} ui.ws = null; }
    ui.wsOpen = false;
    connectWebSocket();
    loadTab(S.activeTab);
    if (S.activeTab !== "overview") loadOverview(true);
    toast(`Switched to ${(S.workspaces.find((w) => w.id === id) || {}).label || id}`, "ok", 2200);
  }

  /* =================================================================== */
  /*  ROUTING                                                             */
  /* =================================================================== */
  function loadTab(tab) {
    if (tab === "overview") loadOverview();
    else if (tab === "controls") loadEas();
    else if (tab === "analytics") CC.pages.analytics.load();
    else if (tab === "journal") CC.pages.journal.load();
    else if (tab === "logs") CC.pages.logs.load();
    else if (tab === "trade") { renderQuotes((S.live && S.live.quotes) || [], true); renderPositions((S.live && S.live.positions) || []); updateTradeCalc(); }
  }

  function switchTab(tab) {
    if (!TABS[tab]) tab = "overview";
    S.activeTab = tab;
    closeSidebar();
    CC.qsa(".tab-panel").forEach((p) => p.classList.toggle("active", p.id === `tab-${tab}`));
    CC.qsa("[data-tab]").forEach((b) => b.classList.toggle("active", b.dataset.tab === tab));
    $("pageTitle").textContent = TABS[tab].title;
    window.scrollTo({ top: 0 });
    loadTab(tab);
    requestAnimationFrame(() => Charts.redrawAll());
  }
  const go = (tab) => { if (location.hash === `#/${tab}`) switchTab(tab); else location.hash = `/${tab}`; };
  CC.hooks.go = go;
  function route() {
    const tab = (location.hash || "").replace(/^#\/?/, "");
    switchTab(TABS[tab] ? tab : "overview");
  }
  window.addEventListener("hashchange", () => { if (!$("appShell").classList.contains("hidden")) route(); });
  CC.qsa("[data-tab]").forEach((b) => b.addEventListener("click", () => go(b.dataset.tab)));
  document.addEventListener("click", (e) => {
    const g = e.target.closest("[data-goto]");
    if (g) go(g.dataset.goto);
  });

  /* =================================================================== */
  /*  WEBSOCKET LIVE STREAM                                               */
  /* =================================================================== */
  function connectWebSocket() {
    if (ui.ws && ui.ws.readyState <= 1) return;
    const proto = location.protocol === "https:" ? "wss" : "ws";
    const base = location.pathname.endsWith("/") ? location.pathname : `${location.pathname}/`;
    const ws = new WebSocket(`${proto}://${location.host}${base}ws/live?workspace=${encodeURIComponent(S.workspace || "ict")}`);
    ui.ws = ws;
    ws.onopen = () => { ui.wsOpen = true; ui.wsRetryMs = 1000; updateConn(); };
    ws.onmessage = (ev) => {
      try {
        const msg = JSON.parse(ev.data);
        if (msg.type === "state" && msg.data) {
          if (msg.data.workspace && S.workspace && msg.data.workspace !== S.workspace) return;
          S.live = msg.data;
          renderLiveState(msg.data);
        }
      } catch (err) { console.error("live render", err); }
    };
    ws.onclose = (ev) => {
      ui.wsOpen = false;
      updateConn();
      if (ev.code === 4401) { showLogin(); return; }
      if (ev.reason === "switch" || ui.ws !== ws) return;
      setTimeout(() => { if (!$("appShell").classList.contains("hidden")) connectWebSocket(); }, ui.wsRetryMs);
      ui.wsRetryMs = Math.min(ui.wsRetryMs * 1.6, 10000);
    };
  }

  function updateConn() {
    const s = S.live || {};
    const pill = $("connPill");
    let cls = "offline", text = "CONNECTING";
    if (!ui.wsOpen) { cls = "stale"; text = "RECONNECTING"; if (!S.live) { cls = "offline"; text = "CONNECTING"; } }
    else if (s.bridge_online) { cls = ""; text = `LIVE · ${s.bridge_age_sec ?? 0}s`; }
    else if (S.live) { cls = "offline"; text = "BRIDGE OFFLINE"; }
    pill.className = `conn-pill ${cls}`;
    pill.querySelector("span").textContent = text;
    const online = !!s.bridge_online && ui.wsOpen;
    $("sidebarDot").className = `status-dot ${online ? "" : "offline"}`;
  }

  /* =================================================================== */
  /*  LIVE STATE RENDERER                                                 */
  /* =================================================================== */
  function renderLiveState(s) {
    const acc = s.account || {};
    const ctrls = s.controls || {};
    updateConn();
    $("bridgeWarning").classList.toggle("hidden", !!s.bridge_online);

    if (acc.currency) CC.setCurrency(acc.currency);
    if (acc.login) {
      const meta = `#${acc.login} · ${acc.server || acc.broker || ""} · Algo ${acc.algo_trading ? "ON" : "OFF"}`;
      setText("accountMeta", meta);
      setText("sidebarAccountMeta", meta);
      setText("sbAccLogin", `#${acc.login}`);
      const isReal = acc.trade_mode === "REAL";
      setText("modeBadge", isReal ? "REAL LIVE" : "DEMO");
      $("modeBadge").className = `badge ${isReal ? "badge-real" : "badge-demo"} hide-sm`;
      setText("sbModeBadge", isReal ? "REAL" : "DEMO");
      $("sbModeBadge").className = `badge ${isReal ? "badge-real" : "badge-demo"}`;
      setText("tradeDeskGuardBadge", isReal ? (acc.allow_live_manual ? "REAL EXECUTION UNLOCKED" : "REAL LOCKED (DEMO ONLY)") : "DEMO EXECUTION READY");
      $("tradeDeskGuardBadge").className = `badge ${isReal ? "badge-real" : "badge-demo"}`;
    }
    const gPaused = !!ctrls.global_paused;
    setText("globalStatusBadge", gPaused ? "ALL PAUSED" : "RUNNING");
    $("globalStatusBadge").className = `badge ${gPaused ? "badge-warn" : "badge-ok"} hide-sm`;
    $("pausedBanner").classList.toggle("hidden", !gPaused);
    const hpt = $("heroPauseToggle");
    if (hpt) {
      hpt.className = `btn btn-sm ${gPaused ? "btn-success" : "btn-ghost"}`;
      hpt.innerHTML = `<svg class="ic ic-sm"><use href="#i-${gPaused ? "play" : "pause"}"/></svg><span>${gPaused ? "Resume EAs" : "Pause EAs"}</span>`;
      hpt.dataset.paused = gPaused ? "1" : "0";
    }

    const ctrlSig = JSON.stringify(ctrls);
    if (ui.lastCtrlSig && ctrlSig !== ui.lastCtrlSig && S.activeTab === "controls") loadEas();
    ui.lastCtrlSig = ctrlSig;

    renderAccount(acc, s.positions || [], s.portfolio_risk || {});
    renderPositions(s.positions || []);
    renderPendingOrders(s.orders || []);
    renderQuotes(s.quotes || []);
    renderExposure(s.positions || []);
    if (window.Inspector && Inspector.isOpen()) Inspector.onLiveState(s);
    const n = (s.positions || []).length;
    const nc = $("navPosCount");
    nc.textContent = String(n);
    nc.classList.toggle("hidden", n === 0);

    // Browser tab title mirrors floating P&L
    if (acc.profit !== undefined) {
      const t = `${acc.profit >= 0 ? "▲" : "▼"} ${fmtMoney(acc.profit, true)} · Command Center`;
      if (t !== ui.lastTitle) { document.title = t; ui.lastTitle = t; }
    }
  }

  function renderAccount(acc, positions, pr = {}) {
    if (acc.balance === undefined) return;
    const eq = Number(acc.equity), bal = Number(acc.balance), fl = Number(acc.profit || 0);
    setText("kpiCurrency", `(${S.currency})`);
    setText("kpiEquity", fmtMoney(eq));
    const d = eq - bal;
    setText("kpiEquityDelta", `${fmtMoney(d, true)} (${bal ? ((d / bal) * 100).toFixed(2) : "0.00"}%)`);
    $("kpiEquityDelta").className = `delta mono ${pnlClass(d)}`;
    setText("kpiBalance", fmtMoney(bal));
    setText("kpiLeverage", acc.leverage ? `Leverage 1:${acc.leverage}` : "Leverage --");
    setText("kpiFloating", fmtMoney(fl, true), pnlClass(fl));
    setText("kpiFloatPct", `${eq ? ((fl / eq) * 100).toFixed(2) : "0.00"}% of equity`);

    // Active Risk at SL (Capital vs Entry) vs Expected Target — balanced R:R view
    const curRisk = Number(pr.total_current_risk_usd ?? 0);
    const eqRisk = Number(pr.total_equity_risk_usd ?? 0);
    const locked = Number(pr.total_locked_profit_usd ?? 0);
    const expTp = Number(pr.total_expected_profit_usd ?? 0);
    const rrEl = $("kpiPortfolioRR"), riskBar = $("kpiRRRiskBar"), tpBar = $("kpiRRTargetBar");
    if (!positions.length) {
      setText("kpiActiveRisk", "$0.00", "rt-val");
      setText("kpiActiveRiskPct", "");
      setText("kpiActiveReward", "$0.00", "rt-val muted");
      setText("kpiActiveRewardPct", "");
      if (rrEl) { rrEl.textContent = "Flat"; rrEl.className = "rr-pill tnum"; }
      if (riskBar) riskBar.style.width = "0%";
      if (tpBar) tpBar.style.width = "0%";
      setText("kpiActiveTarget", "No active exposure");
    } else {
      const riskPct = Number(pr.risk_pct_of_equity ?? 0);
      const tpPct = Number(pr.expected_pct_of_equity ?? 0);
      if (curRisk <= 0.01 && locked > 0) {
        setText("kpiActiveRisk", `${fmtMoney(locked, true)}`, "rt-val pos");
        setText("kpiActiveRiskPct", "locked");
      } else {
        setText("kpiActiveRisk", `${fmtMoney(-curRisk)}`, `rt-val ${curRisk > 0 ? "neg" : ""}`);
        setText("kpiActiveRiskPct", `${riskPct.toFixed(2)}%`);
      }
      setText("kpiActiveReward", expTp > 0 ? fmtMoney(expTp, true) : "--", `rt-val ${expTp > 0 ? "pos" : "muted"}`);
      setText("kpiActiveRewardPct", expTp > 0 ? `${tpPct.toFixed(2)}%` : "");

      const rrRatio = curRisk > 0.01 && expTp > 0 ? (expTp / curRisk) : 0;
      if (rrEl) {
        rrEl.textContent = rrRatio > 0 ? `1 : ${rrRatio.toFixed(2)} R:R` : (locked > 0 ? "Risk-Free" : "--");
        rrEl.className = `rr-pill tnum ${rrRatio >= 1.8 || locked > 0 ? "pos" : ""}`;
      }
      const denom = Math.max(curRisk + Math.max(0, expTp), 0.01);
      if (riskBar) riskBar.style.width = `${((curRisk / denom) * 100).toFixed(1)}%`;
      if (tpBar) tpBar.style.width = `${((Math.max(0, expTp) / denom) * 100).toFixed(1)}%`;

      const parts = [];
      if (eqRisk > 0.01) parts.push(`Eq SL ${fmtMoney(-eqRisk)} (${pr.equity_risk_pct_of_equity ?? 0}%)`);
      if (locked > 0 && curRisk > 0.01) parts.push(`Locked +${fmtMoney(locked)}`);
      setText("kpiActiveTarget", parts.length ? parts.join(" · ") : `${positions.length} active position${positions.length === 1 ? "" : "s"}`);
    }

    const margin = Number(acc.margin || 0);
    const used = eq > 0 ? Math.min(100, (margin / eq) * 100) : 0;
    setText("kpiMarginLevel", margin > 0 ? `${fmtNum(acc.margin_level, 0)}%` : "No margin used");
    const bar = $("kpiMarginBar");
    bar.style.width = `${used.toFixed(1)}%`;
    bar.style.background = used >= 60 ? "var(--neg)" : used >= 30 ? "var(--warn)" : "var(--pos)";
    setText("kpiFreeMarginTop", `Free ${fmtMoney(acc.margin_free)} · Used ${used.toFixed(1)}%`);

    const buys = positions.filter((p) => p.side === "BUY"), sells = positions.filter((p) => p.side !== "BUY");
    const net = buys.reduce((s, p) => s + Number(p.volume), 0) - sells.reduce((s, p) => s + Number(p.volume), 0);
    setText("kpiExposure", `${positions.length} pos · Net ${net >= 0 ? "+" : ""}${net.toFixed(2)} lots · ${buys.length}L/${sells.length}S`);
    renderToday();
  }

  function renderToday() {
    const a = S.overview && S.overview.analytics;
    if (!a) return;
    const key = new Date().toISOString().slice(0, 10);
    const d = (a.daily_pnl || []).find((x) => x.date === key);
    setText("kpiToday", fmtMoney(d ? d.net_pnl : 0, true), pnlClass(d ? d.net_pnl : 0));
    setText("kpiTodaySub", d ? `${d.trades} trades · ${d.wins}W / ${d.trades - d.wins}L · ${fmtR(d.total_r, 1)}` : "No closed trades today");
  }

  /* -------------------------------------------------------- positions */
  function posRCell(p) {
    const r = Number(p.current_r) || 0;
    const w = Math.min(Math.abs(r) / 2.5, 1) * 50;
    return `<div class="r-cell"><b class="${pnlClass(r)}">${fmtR(r)}</b>
      <div class="r-bar"><i class="${r >= 0 ? "p" : "n"}" style="width:${w.toFixed(1)}%"></i></div>
      <span class="r-sub">+${Number(p.mfe_r || 0).toFixed(1)} / -${Number(p.mae_r || 0).toFixed(1)}</span></div>`;
  }
  const posActions = (p) => `<div class="action-group">
      <button class="btn btn-soft-info btn-xs" data-act="mod" data-tk="${p.ticket}" title="Modify SL / TP">SL/TP</button>
      <button class="btn btn-soft-warn btn-xs" data-act="be" data-tk="${p.ticket}" title="Move SL to break-even">BE</button>
      <button class="btn btn-soft-warn btn-xs" data-act="half" data-tk="${p.ticket}" title="Close 50%">50%</button>
      <button class="btn btn-soft-neg btn-xs" data-act="close" data-tk="${p.ticket}" title="Close position">Close</button></div>`;

  function riskTargetCell(p) {
    const rUsd = p.risk_usd != null ? fmtMoney(-p.risk_usd) : "--";
    const tpUsd = p.expected_profit_usd != null ? fmtMoney(p.expected_profit_usd, true) : "--";
    const tag = p.sl_status === "LOCKED_PROFIT" ? `<span class="pos">Locked +${fmtMoney(p.locked_profit_usd)}</span>`
      : p.sl_status === "BREAKEVEN" ? `<span class="pos">BE (0 risk)</span>`
      : `<span class="neg">${rUsd}</span>`;
    return `<div class="px-stack">${tag}<small class="pos">TP ${tpUsd}${p.planned_rr ? ` (${Number(p.planned_rr).toFixed(1)}R)` : ""}</small></div>`;
  }

  function renderPositions(positions) {
    $("openPosCount").textContent = String(positions.length);
    $("tdPosCount").textContent = String(positions.length);
    const q = ($("posSearch") ? $("posSearch").value : "").trim().toLowerCase();
    const list = q ? positions.filter((p) =>
      `${p.ticket} ${p.symbol} ${p.strategy_label || p.strategy} ${p.timeframe || ""} ${p.comment_display || p.comment || ""}`.toLowerCase().includes(q)
    ) : positions;
    const nowS = Date.now() / 1000;
    const getter = ui.posSort.key === "age" ? (p) => nowS - (Number(p.open_epoch) || nowS)
      : ["volume", "profit", "current_r", "ticket", "risk_usd"].includes(ui.posSort.key) ? (p) => Number(p[ui.posSort.key] ?? -1e9) : (p) => String(p[ui.posSort.key] ?? "");
    const sorted = CC.sortBy(list, ui.posSort.key, ui.posSort.dir, getter);

    const total = positions.reduce((s, p) => s + Number(p.profit || 0), 0);
    const lots = positions.reduce((s, p) => s + Number(p.volume || 0), 0);
    const totRisk = positions.reduce((s, p) => s + Number(p.current_risk_usd || 0), 0);
    const totTarget = positions.reduce((s, p) => s + Number(p.expected_profit_usd || 0), 0);
    $("posTotals").innerHTML = positions.length
      ? `${positions.length} pos · ${lots.toFixed(2)} lots · Risk ${fmtMoney(-totRisk)} · Target <b class="pos">${fmtMoney(totTarget, true)}</b> · <b class="${pnlClass(total)}">${fmtMoney(total, true)}</b>` : "";

    CC.syncRows($("openPosBody"), sorted, (p) => p.ticket, (p) => {
      const cur = Number(p.current_price);
      const label = p.strategy_label || p.strategy;
      return [
        { h: `#${p.ticket}`, cls: "mono muted" },
        { h: `<div class="strat"><div class="strat-top"><span>${esc(label)}</span>${p.timeframe ? `<span class="tf-pill">${esc(p.timeframe)}</span>` : ""}</div><small>#${p.magic}${p.comment_display ? ` · ${esc(p.comment_display.slice(0, 22))}` : ""}</small></div>` },
        { h: `<span class="sym">${esc(p.symbol)}</span>` },
        { h: CC.sideTag(p.side) },
        { h: Number(p.volume).toFixed(2), cls: "num mono" },
        { h: `<div class="px-stack"><b>${esc(CC.fmtPx(p.symbol, p.current_price))}</b><small>${esc(CC.fmtPx(p.symbol, p.open_price))}</small></div>`, cls: "num mono", v: cur },
        { h: `<div class="px-stack"><small>SL ${p.sl ? esc(CC.fmtPx(p.symbol, p.sl)) : "--"}</small><small>TP ${p.tp ? esc(CC.fmtPx(p.symbol, p.tp)) : "--"}</small></div>`, cls: "num mono muted" },
        { h: riskTargetCell(p), cls: "num mono" },
        { h: posRCell(p), cls: "num" },
        { h: CC.fmtDur(nowS - (Number(p.open_epoch) || nowS)), cls: "num mono muted" },
        { h: `<b>${fmtMoney(p.profit, true)}</b>`, cls: `num mono ${pnlClass(p.profit)}`, v: Number(p.profit) },
        { h: posActions(p), cls: "actions-col" },
      ];
    }, CC.empty(12, positions.length ? "No positions match filter" : "No open positions", "i-activity"));

    const allSorted = q ? CC.sortBy(positions, ui.posSort.key, ui.posSort.dir, getter) : sorted;
    CC.syncRows($("tdPosBody"), allSorted, (p) => p.ticket, (p) => [
      { h: `<div class="strat"><span class="sym">${esc(p.symbol)}</span><small>${esc(p.timeframe || "")}</small></div>` },
      { h: CC.sideTag(p.side) },
      { h: Number(p.volume).toFixed(2), cls: "num mono" },
      { h: riskTargetCell(p), cls: "num mono" },
      { h: fmtR(p.current_r), cls: `num mono ${pnlClass(p.current_r)}` },
      { h: `<b>${fmtMoney(p.profit, true)}</b>`, cls: `num mono ${pnlClass(p.profit)}`, v: Number(p.profit) },
      { h: `<div class="action-group"><button class="btn btn-soft-info btn-xs" data-act="mod" data-tk="${p.ticket}">SL/TP</button><button class="btn btn-soft-neg btn-xs" data-act="close" data-tk="${p.ticket}">Close</button></div>`, cls: "actions-col" },
    ], CC.empty(7, "No open positions", "i-activity"));
  }
  if ($("posSearch")) $("posSearch").addEventListener("input", () => S.live && renderPositions(S.live.positions || []));
  CC.bindSort($("posTable"), ui.posSort, () => S.live && renderPositions(S.live.positions || []));

  /* ------------------------------------------------- modify SL/TP modal */
  let modPos = null;
  function updateModPreview() {
    if (!modPos) return;
    const info = S.symInfo[modPos.symbol];
    const pip = info ? info.pip : null;
    const entry = Number(modPos.open_price);
    const isBuy = modPos.side === "BUY";
    const sl = CC.num($("modSlInput").value);
    const tp = CC.num($("modTpInput").value);
    const slDist = sl && sl > 0 ? Math.abs(entry - sl) : null;
    const tpDist = tp && tp > 0 ? Math.abs(tp - entry) : null;
    const slWrong = sl && sl > 0 && (isBuy ? sl >= Number(modPos.current_price) : sl <= Number(modPos.current_price));
    const tpWrong = tp && tp > 0 && (isBuy ? tp <= Number(modPos.current_price) : tp >= Number(modPos.current_price));
    setText("modSlDist", slDist ? `${pip ? (slDist / pip).toFixed(1) + "p" : slDist.toFixed(5)}${slWrong ? " ⚠" : ""}` : "None", slWrong ? "neg" : "");
    const rr = slDist && tpDist ? tpDist / slDist : null;
    setText("modTpDist", tpDist ? `${pip ? (tpDist / pip).toFixed(1) + "p" : tpDist.toFixed(5)}${rr ? ` · ${rr.toFixed(2)}R` : ""}${tpWrong ? " ⚠" : ""}` : "None", tpWrong ? "neg" : "");
  }
  function openModifyModal(tk) {
    const p = ((S.live && S.live.positions) || []).find((x) => Number(x.ticket) === tk);
    if (!p) { toast(`Position #${tk} not found`, "err"); return; }
    modPos = p;
    const info = S.symInfo[p.symbol];
    const dp = info ? info.digits : 5;
    $("modTitle").textContent = `Modify #${p.ticket}`;
    $("modSub").textContent = `${p.symbol} · ${p.side} · ${Number(p.volume).toFixed(2)} lots · ${p.strategy}`;
    $("modMeta").innerHTML = `<span>Entry <b>${esc(CC.fmtPx(p.symbol, p.open_price))}</b></span>
      <span>Current <b>${esc(CC.fmtPx(p.symbol, p.current_price))}</b></span>
      <span>P&amp;L <b class="${pnlClass(p.profit)}">${fmtMoney(p.profit, true)}</b></span>
      <span>Live R <b class="${pnlClass(p.current_r)}">${fmtR(p.current_r)}</b></span>`;
    $("modSlInput").value = p.sl ? Number(p.sl).toFixed(dp) : "0";
    $("modTpInput").value = p.tp ? Number(p.tp).toFixed(dp) : "0";
    updateModPreview();
    $("modifyModal").classList.remove("hidden");
    setTimeout(() => $("modSlInput").focus(), 30);
  }
  ["modSlInput", "modTpInput"].forEach((id) => $(id).addEventListener("input", updateModPreview));
  $("modQuickChips").addEventListener("click", (e) => {
    const b = e.target.closest("[data-mod-quick]");
    if (!b || !modPos) return;
    const info = S.symInfo[modPos.symbol];
    const dp = info ? info.digits : 5;
    const pip = info ? info.pip : 0.0001;
    const entry = Number(modPos.open_price);
    const isBuy = modPos.side === "BUY";
    const sgn = isBuy ? 1 : -1;
    const act = b.dataset.modQuick;
    const curSl = CC.num($("modSlInput").value) || Number(modPos.sl) || 0;
    const riskDist = curSl > 0 ? Math.abs(entry - curSl) : 15 * pip;
    if (act === "be") $("modSlInput").value = (entry + sgn * 0.5 * pip).toFixed(dp);
    else if (act === "tp2") $("modTpInput").value = (entry + sgn * riskDist * 2).toFixed(dp);
    else if (act === "tp3") $("modTpInput").value = (entry + sgn * riskDist * 3).toFixed(dp);
    else if (act === "clear-tp") $("modTpInput").value = "0";
    updateModPreview();
  });
  ["modCancelBtn", "modCloseBtn"].forEach((id) => $(id).addEventListener("click", () => $("modifyModal").classList.add("hidden")));
  $("modifyForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    if (!modPos) return;
    const sl = CC.num($("modSlInput").value);
    const tp = CC.num($("modTpInput").value);
    const btn = $("modSaveBtn");
    btn.disabled = true;
    try {
      const r = await api(`api/positions/${modPos.ticket}/modify`, { method: "POST", body: { sl: sl ?? 0, tp: tp ?? 0 } });
      $("modifyModal").classList.add("hidden");
      toast(r.message || `Position #${modPos.ticket} updated`, "ok");
      loadOverview(true);
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
    finally { btn.disabled = false; }
  });

  async function positionAction(act, tk) {
    if (act === "mod") { openModifyModal(tk); return; }
    try {
      let r;
      if (act === "be") {
        if (!(await CC.confirm("Move SL to break-even", `Move the stop loss on position #${tk} to entry + 0.5 pips?`, "Move to BE", "btn-warn"))) return;
        r = await api(`api/positions/${tk}/be`, { method: "POST", body: { lock_pips: 0.5 } });
      } else if (act === "half") {
        if (!(await CC.confirm("Partial close (50%)", `Close 50% of position #${tk} at market?`, "Close 50%", "btn-warn"))) return;
        r = await api(`api/positions/${tk}/close`, { method: "POST", body: { close_pct: 50 } });
      } else if (act === "close") {
        if (!(await CC.confirm("Close position", `Close 100% of position #${tk} at market?`, "Close position", "btn-danger"))) return;
        r = await api(`api/positions/${tk}/close`, { method: "POST", body: { close_pct: 100 } });
      }
      toast((r && r.message) || "Done", "ok");
      loadOverview(true);
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  }
  CC.hooks.positionAction = positionAction;
  CC.hooks.openTicket = openTicket;
  CC.hooks.getTicks = (sym) => ui.ticks[sym] || [];

  ["openPosBody", "tdPosBody"].forEach((id) =>
    $(id).addEventListener("click", (e) => {
      const b = e.target.closest("button[data-act]");
      if (b) { e.stopPropagation(); positionAction(b.dataset.act, Number(b.dataset.tk)); return; }
      const tr = e.target.closest("tr[data-key]");
      if (tr && window.Inspector) {
        const list = Array.from($(id).querySelectorAll("tr[data-key]")).map((r) => Number(r.dataset.key));
        Inspector.openPosition(Number(tr.dataset.key), list);
      }
    }));

  /* ---------------------------------------------------------- orders */
  function renderPendingOrders(orders) {
    $("pendingOrdCount").textContent = String(orders.length);
    CC.syncRows($("pendingOrdBody"), orders, (o) => o.ticket, (o) => [
      { h: `#${o.ticket}`, cls: "mono muted" },
      { h: `<div class="strat"><span>${esc(o.strategy)}</span><small>#${o.magic}</small></div>` },
      { h: `<span class="sym">${esc(o.symbol)}</span>` },
      { h: CC.badge(String(o.type).replace("ORDER_TYPE_", "").replace("_", " "), "muted") },
      { h: esc(CC.fmtPx(o.symbol, o.price)), cls: "num mono" },
      { h: `<button class="btn btn-soft-neg btn-xs" data-cancel-ord="${o.ticket}">Cancel</button>`, cls: "actions-col" },
    ], CC.empty(6, "No pending orders", "i-activity"));
  }
  $("pendingOrdBody").addEventListener("click", async (e) => {
    const btn = e.target.closest("button[data-cancel-ord]");
    if (!btn) return;
    const tk = Number(btn.dataset.cancelOrd);
    if (!(await CC.confirm("Cancel pending order", `Delete pending order #${tk}?`, "Cancel order", "btn-danger"))) return;
    try { const r = await api(`api/orders/${tk}/cancel`, { method: "POST" }); toast(r.message || "Order canceled", "ok"); }
    catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  });

  /* ---------------------------------------------------------- exposure */
  function renderExposure(positions) {
    const el = $("exposureList");
    if (!positions.length) { el.innerHTML = `<div class="empty-state"><svg class="ic"><use href="#i-layers"/></svg><div>Flat — no open exposure</div></div>`; return; }
    const by = {};
    positions.forEach((p) => {
      const b = (by[p.symbol] = by[p.symbol] || { symbol: p.symbol, net: 0, gross: 0, pnl: 0, n: 0 });
      const v = Number(p.volume) * (p.side === "BUY" ? 1 : -1);
      b.net += v; b.gross += Math.abs(v); b.pnl += Number(p.profit || 0); b.n++;
    });
    const rows = Object.values(by).sort((a, b) => Math.abs(b.net) - Math.abs(a.net) || b.gross - a.gross);
    const max = Math.max(...rows.map((r) => Math.max(Math.abs(r.net), r.gross * 0.0001)), 0.01);
    const html = rows.map((r) => {
      const w = (Math.abs(r.net) / max) * 50;
      return `<div class="ex-row"><span class="sym">${esc(r.symbol)}</span>
        <div class="ex-bar" title="Net ${r.net.toFixed(2)} lots"><i class="${r.net >= 0 ? "l" : "s"}" style="width:${w.toFixed(1)}%"></i></div>
        <div class="ex-meta mono"><b class="${pnlClass(r.pnl)}">${fmtMoney(r.pnl, true)}</b><small>${r.net >= 0 ? "+" : ""}${r.net.toFixed(2)} lots · ${r.n} pos</small></div></div>`;
    }).join("");
    if (el.dataset.h !== html) { el.innerHTML = html; el.dataset.h = html; }
  }

  /* ------------------------------------------------------------ quotes */
  function renderQuotes(quotes, force) {
    const nowMs = Date.now();
    quotes.forEach((q) => {
      const bid = Number(q.bid);
      S.symInfo[q.symbol] = { digits: Number(q.digits), pip: Number(q.pip_size), bid, ask: Number(q.ask), spread: Number(q.spread_pips), vmin: q.vol_min };
      const buf = (ui.ticks[q.symbol] = ui.ticks[q.symbol] || []);
      if (!buf.length || nowMs - buf[buf.length - 1][0] >= 750) {
        buf.push([nowMs, bid]);
        if (buf.length > 120) buf.shift();
      }
    });
    // ticker strip
    const strip = $("tickerStrip");
    if (!quotes.length) {
      if (strip.dataset.sig) { strip.dataset.sig = ""; strip.innerHTML = `<span class="ticker-empty">Waiting for live quotes from MT5…</span>`; }
    } else {
      const sig = quotes.map((q) => q.symbol).join(",");
      if (strip.dataset.sig !== sig) {
        strip.dataset.sig = sig;
        strip.innerHTML = quotes.map((q) => `<div class="tk" data-sym="${esc(q.symbol)}" role="button" tabindex="0" title="Open ticket for ${esc(q.symbol)}"><b>${esc(q.symbol)}</b><span class="px mono"></span><span class="arr"></span><span class="sp"></span></div>`).join("");
      }
      quotes.forEach((q) => {
        const el = strip.querySelector(`[data-sym="${CSS.escape(q.symbol)}"]`);
        if (!el) return;
        const bid = Number(q.bid), prev = ui.prevBid[q.symbol];
        if (prev !== undefined && bid !== prev) { el.classList.toggle("up", bid > prev); el.classList.toggle("down", bid < prev); el.querySelector(".arr").textContent = bid > prev ? "▲" : "▼"; }
        ui.prevBid[q.symbol] = bid;
        const px = el.querySelector(".px"), txt = CC.fmtPx(q.symbol, q.bid);
        if (px.textContent !== txt) px.textContent = txt;
        el.querySelector(".sp").textContent = `${Number(q.spread_pips).toFixed(1)}p`;
      });
    }

    // trade desk select
    const sel = $("tdSymbol");
    const syms = quotes.map((q) => q.symbol);
    if (syms.length && sel.dataset.sig !== syms.join(",")) {
      const prev = sel.value;
      sel.dataset.sig = syms.join(",");
      sel.innerHTML = syms.map((s) => `<option value="${esc(s)}">${esc(s)}</option>`).join("");
      if (prev && syms.includes(prev)) sel.value = prev;
    } else if (!syms.length && !sel.options.length) {
      ["EURUSDm", "GBPUSDm", "USDJPYm", "USTECm", "US500m", "XAUUSDm"].forEach((s) => sel.appendChild(new Option(s, s)));
    }

    if (S.activeTab !== "trade" && !force) return;
    const filter = $("quoteSearch").value.trim().toLowerCase();
    const list = filter ? quotes.filter((q) => q.symbol.toLowerCase().includes(filter)) : quotes;
    const selSym = sel.value;
    CC.syncRows($("quotesBody"), list, (q) => q.symbol, (q) => [
      { h: `<span class="sym">${esc(q.symbol)}</span>${q.symbol === selSym ? ' <span class="badge badge-demo">TICKET</span>' : ""}` },
      { h: esc(CC.fmtPx(q.symbol, q.bid)), cls: "num mono", v: Number(q.bid) },
      { h: esc(CC.fmtPx(q.symbol, q.ask)), cls: "num mono", v: Number(q.ask) },
      { h: Number(q.spread_pips).toFixed(1), cls: "num mono muted" },
    ], CC.empty(4, quotes.length ? "No symbols match" : "Waiting for live MT5 quotes…", "i-activity"));
    updateTradeCalc();
  }
  $("quotesBody").addEventListener("click", (e) => {
    const tr = e.target.closest("tr[data-key]");
    if (tr) { $("tdSymbol").value = tr.dataset.key; updateTradeCalc(); renderQuotes((S.live && S.live.quotes) || [], true); }
  });
  $("quoteSearch").addEventListener("input", () => renderQuotes((S.live && S.live.quotes) || [], true));
  $("tickerStrip").addEventListener("click", (e) => { const t = e.target.closest(".tk"); if (t) openTicket(t.dataset.sym); });
  $("tickerStrip").addEventListener("keydown", (e) => { if (e.key === "Enter") { const t = e.target.closest(".tk"); if (t) openTicket(t.dataset.sym); } });

  function openTicket(sym) {
    const sel = $("tdSymbol");
    if (![...sel.options].some((o) => o.value === sym)) sel.appendChild(new Option(sym, sym));
    sel.value = sym;
    go("trade");
    updateTradeCalc();
  }

  /* =================================================================== */
  /*  OVERVIEW                                                            */
  /* =================================================================== */
  function renderPerformance(a, days) {
    const k = a.kpis;
    $("perfRange").textContent = `${days} days`;
    $("winRing").style.setProperty("--p", String(k.total_trades ? k.win_rate : 0));
    setText("wrVal", k.total_trades ? `${k.win_rate}%` : "--");
    setText("kpiNetPnl", fmtMoney(k.net_pnl, true), pnlClass(k.net_pnl));
    setText("kpiTotalR", `${fmtR(k.total_r, 1)} · ${k.total_trades} trades`);
    setText("kpiWL", `${k.wins}W / ${k.losses}L`);
    setText("pfVal", fmtNum(k.profit_factor), k.profit_factor >= 1.5 ? "pos" : k.profit_factor < 1 && k.total_trades ? "neg" : "");
    setText("expVal", `${fmtMoney(k.expectancy_usd, true)} · ${fmtR(k.expectancy_r)}`, pnlClass(k.expectancy_usd));
    setText("payoffVal", fmtNum(k.payoff_ratio));
    setText("sharpeVal", fmtNum(k.sharpe));
    setText("ddVal", k.max_dd_usd ? fmtMoney(-k.max_dd_usd) : "--");
    setText("recoveryVal", fmtNum(k.recovery_factor));
    setText("mfeMaeVal", k.avg_mfe_r !== null ? `+${k.avg_mfe_r}R / -${k.avg_mae_r}R` : "Collecting…");
    setText("holdVal", k.avg_hold_min ? CC.fmtDur(k.avg_hold_min * 60) : "--");
  }

  function renderScoreboard(rows) {
    const max = Math.max(1, ...rows.map((r) => Math.abs(r.net_pnl)));
    $("strategyScoreBody").innerHTML = rows.length ? rows.map((r) => {
      const w = Math.min(100, (Math.abs(r.net_pnl) / max) * 100);
      return `<tr data-sb-magic="${r.magic}" style="cursor:pointer;${r.trades ? "" : "opacity:.5"}" title="Inspect ${esc(r.label)} in Analytics">
        <td><div class="strat"><span>${esc(r.label)}</span><small>#${r.magic} · ${esc(r.family || "")}</small></div></td>
        <td class="num mono">${r.trades}</td><td class="num mono">${r.trades ? r.win_rate + "%" : "--"}</td>
        <td class="num mono">${r.trades ? r.profit_factor : "--"}</td>
        <td class="num mono ${pnlClass(r.net_pnl)}"><div class="pnl-bar-wrap"><b>${fmtMoney(r.net_pnl, true)}</b><div class="pnl-bar"><i class="${r.net_pnl >= 0 ? "pos" : "neg"}" style="width:${r.trades ? w.toFixed(1) : 0}%"></i></div></div></td></tr>`;
    }).join("") : CC.empty(5, "No strategies registered");
  }
  $("strategyScoreBody").addEventListener("click", (e) => {
    const tr = e.target.closest("tr[data-sb-magic]");
    if (tr && CC.pages.analytics.openForStrategy) CC.pages.analytics.openForStrategy(tr.dataset.sbMagic);
  });

  function renderRecent(trades) {
    $("recentTradesBody").innerHTML = trades.length ? trades.slice(0, 12).map((t) => `
      <tr data-rec-id="${t.position_id}" style="cursor:pointer" title="Inspect closed trade #${t.position_id}">
        <td class="mono">${esc(CC.fmtDateTime(t.exit_time))}</td>
        <td><div class="strat"><div class="strat-top"><span>${esc(t.strategy_label || t.strategy)}</span>${t.timeframe ? `<span class="tf-pill">${esc(t.timeframe)}</span>` : ""}</div></div></td>
        <td class="sym">${esc(t.symbol)}</td>
        <td class="num mono ${pnlClass(t.realized_r)}">${fmtR(t.realized_r)}</td>
        <td class="num mono muted">${t.mfe_r !== null && t.mfe_r !== undefined ? `+${Number(t.mfe_r).toFixed(1)}/-${Number(t.mae_r ?? 0).toFixed(1)}` : "--"}</td>
        <td class="num mono ${pnlClass(t.net_profit)}"><b>${fmtMoney(t.net_profit, true)}</b></td></tr>`).join("")
      : CC.empty(6, "No closed trades yet", "i-journal");
  }
  $("recentTradesBody").addEventListener("click", (e) => {
    const tr = e.target.closest("tr[data-rec-id]");
    if (!tr) return;
    const list = Array.from($("recentTradesBody").querySelectorAll("tr[data-rec-id]")).map((r) => Number(r.dataset.recId));
    if (window.Inspector) Inspector.openTrade(Number(tr.dataset.recId), list);
    else if (CC.pages.journal.openWithFilter) CC.pages.journal.openWithFilter({ positionId: Number(tr.dataset.recId) });
  });

  function axisFmt(span) {
    return span < 6000 ? (v) => `${S.ccy}${Math.round(v).toLocaleString()}` : (v) => CC.fmtMoneyCompact(v);
  }

  function drawOverviewCharts() {
    const ov = S.overview;
    if (!ov) return;
    const a = ov.analytics;
    const tc = a.trade_curve || [];
    const eq = ov.equity_curve || [];
    let mode = ui.eqMode, note = "";
    if (mode === "equity" && eq.length < 2) { mode = "pnl"; note = "Equity snapshots still collecting — showing closed P&L"; }
    const pos = css("--pos"), neg = css("--neg"), acc = css("--accent");
    const tms = (p) => CC.isoToMs(p.exit_time);
    const useTime = tc.length && !Number.isNaN(tms(tc[0]));
    const tcX = (p, i) => (useTime ? tms(p) : i + 1);
    let cfg;
    if (mode === "equity") {
      const vals = eq.map((p) => p.equity), span = Math.max(...vals) - Math.min(...vals);
      const t0 = eq[0].ts_epoch * 1000, t1 = eq[eq.length - 1].ts_epoch * 1000;
      const lastEq = eq[eq.length - 1].equity;
      setText("curveHeadline", fmtMoney(lastEq), "");
      $("curveSubtitle").textContent = `Account equity vs balance · ${eq.length} snapshots`;
      cfg = {
        series: [
          { name: "Equity", points: eq.map((p) => [p.ts_epoch * 1000, p.equity]), color: acc, fill: true },
          { name: "Balance", points: eq.map((p) => [p.ts_epoch * 1000, p.balance]), color: css("--text-3"), width: 1.4, dash: [4, 3] },
        ],
        yFmt: axisFmt(span), xFmt: CC.smartTimeFmt(t0, t1), tipTitle: (v) => CC.fmtDayTime(v),
      };
    } else if (mode === "dd") {
      setText("curveHeadline", a.kpis.max_dd_usd ? fmtMoney(-a.kpis.max_dd_usd) : "$0.00", a.kpis.max_dd_usd ? "neg" : "");
      $("curveSubtitle").textContent = `Drawdown from peak · max ${fmtMoney(-a.kpis.max_dd_usd)}`;
      cfg = { series: [{ name: "Drawdown", points: tc.map((p, i) => [tcX(p, i), -p.dd]), color: neg, fill: "baseline", step: true }], baseline: 0, yMax: 0, yFmt: (v) => CC.fmtMoneyCompact(v) };
    } else {
      const lastPnl = tc.length ? tc[tc.length - 1].cum_pnl : 0;
      setText("curveHeadline", fmtMoney(lastPnl, true), pnlClass(lastPnl));
      $("curveSubtitle").textContent = note || `Cumulative realized P&L · ${tc.length} trades`;
      cfg = {
        series: [{ name: "Cumulative P&L", points: tc.map((p, i) => [tcX(p, i), p.cum_pnl]), step: true, fill: "baseline", color: (pts) => (pts[pts.length - 1][1] >= 0 ? pos : neg) }],
        baseline: 0, yFmt: (v) => CC.fmtMoneyCompact(v),
      };
    }
    if (mode !== "equity") {
      const tcFmt = useTime ? CC.smartTimeFmt(tms(tc[0]), tms(tc[tc.length - 1])) : (v) => `#${Math.round(v)}`;
      cfg.xFmt = tcFmt;
      cfg.tipTitle = useTime ? (v) => CC.fmtDayTime(v) : (v) => `Trade #${Math.round(v)}`;
    }
    cfg.emptyText = "Needs 2+ closed trades or equity snapshots to plot a curve";
    Charts.line("equityChart", cfg);

    const hs = eq.length >= 2 ? eq.slice(-60).map((p) => p.equity) : tc.slice(-60).map((p) => p.cum_pnl);
    $("heroSpark").innerHTML = Charts.spark(hs, { w: 150, h: 46 });

    const daily = (a.daily_pnl || []).slice(-45);
    Charts.bars("dailyChart", {
      items: daily.map((d) => ({ label: d.date.slice(5), value: d.net_pnl, d })),
      yFmt: (v) => CC.fmtMoneyCompact(v), emptyText: "Daily P&L appears after closed trades",
      tipFmt: (it) => `<div class="tip-head">${esc(it.d.date)}</div>
        <div class="tip-row"><span>Net P&L</span><b>${fmtMoney(it.value, true)}</b></div>
        <div class="tip-row"><span>Trades</span><b>${it.d.trades}</b></div>
        <div class="tip-row"><span>Realized R</span><b>${fmtR(it.d.total_r, 1)}</b></div>`,
    });
  }

  function renderCalendar(data) {
    const map = {};
    (data.daily_pnl || []).forEach((d) => (map[d.date] = d));
    const maxAbs = Math.max(1, ...(data.daily_pnl || []).map((d) => Math.abs(d.net_pnl)));
    const WEEKS = window.innerWidth < 560 ? 17 : 26;
    const today = new Date();
    const end = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), today.getUTCDate()));
    const start = new Date(end);
    start.setUTCDate(start.getUTCDate() - end.getUTCDay() - (WEEKS - 1) * 7);
    let cells = "", months = "", lastMonth = -1;
    for (let w = 0; w < WEEKS; w++) {
      const first = new Date(start); first.setUTCDate(start.getUTCDate() + w * 7);
      const m = first.getUTCMonth();
      months += `<span>${m !== lastMonth ? first.toLocaleDateString(undefined, { month: "short", timeZone: "UTC" }) : ""}</span>`;
      lastMonth = m;
      for (let d = 0; d < 7; d++) {
        const dt = new Date(first); dt.setUTCDate(first.getUTCDate() + d);
        if (dt > end) { cells += `<i class="cal-cell empty"></i>`; continue; }
        const key = dt.toISOString().slice(0, 10);
        const rec = map[key];
        if (!rec || !rec.trades) { cells += `<i class="cal-cell" title="${key} · no trades"></i>`; continue; }
        const l = (0.28 + 0.72 * Math.min(1, Math.abs(rec.net_pnl) / maxAbs)).toFixed(2);
        cells += `<i class="cal-cell ${rec.net_pnl >= 0 ? "up" : "dn"}" style="--l:${l}" title="${key} · ${fmtMoney(rec.net_pnl, true)} · ${rec.trades} trades"></i>`;
      }
    }
    $("calendarHeat").innerHTML = `<div class="cal-months">${months}</div><div class="cal">${cells}</div>
      <div class="cal-legend"><span>Loss</span><i style="background:var(--neg)"></i><i style="background:color-mix(in srgb,var(--neg) 40%,var(--surface-3))"></i><i style="background:var(--surface-3)"></i><i style="background:color-mix(in srgb,var(--pos) 40%,var(--surface-3))"></i><i style="background:var(--pos)"></i><span>Profit</span></div>`;
  }

  async function loadCalendar() {
    if (ui.cal.data && ui.cal.ws === S.workspace && Date.now() - ui.cal.ts < 300000) return renderCalendar(ui.cal.data);
    try {
      const d = await api("api/analytics?days=190");
      ui.cal = { ts: Date.now(), ws: S.workspace, data: d.analytics };
      renderCalendar(d.analytics);
    } catch (err) { if (CC.quiet(err)) console.warn(err); }
  }

  async function refreshWorkspacePulse() {
    try {
      const res = await api("api/workspaces/summary");
      const el = $("wsPulseStrip");
      if (!el || !res || !res.workspaces || res.workspaces.length <= 1) return;
      el.innerHTML = res.workspaces.map((w) => {
        const fl = w.floating_pnl != null ? fmtMoney(w.floating_pnl, true) : "--";
        return `<div class="wsp-row ${w.id === S.workspace ? "active" : ""} ${w.bridge_online ? "" : "off"}" data-ws-pick="${esc(w.id)}" title="${esc(w.label)}: Equity ${w.equity != null ? fmtMoney(w.equity) : "--"}">
          <span class="wsp-l"><i></i><span>${esc(w.label)}</span></span>
          <span class="wsp-r ${pnlClass(w.floating_pnl)}">${w.open_positions}p · ${fl}</span>
        </div>`;
      }).join("");
    } catch (_) {}
  }
  if ($("wsPulseStrip")) $("wsPulseStrip").addEventListener("click", (e) => {
    const r = e.target.closest("[data-ws-pick]");
    if (r) switchWorkspace(r.dataset.wsPick);
  });

  async function loadOverview(silent) {
    try {
      const data = await api(`api/overview?days=${ui.days}`);
      S.overview = data;
      ui.last.overview = Date.now();
      if (data.state) { S.live = data.state; renderLiveState(data.state); }
      renderPerformance(data.analytics, ui.days);
      renderScoreboard(data.analytics.by_strategy || []);
      renderRecent(data.recent_trades || []);
      renderToday();
      drawOverviewCharts();
      if (data.strategies) CC.fillStrategySelects(data.strategies, ["anStrategyFilter", "logMagicFilter", "jrStrategy"]);
      loadCalendar();
      refreshWorkspacePulse();
    } catch (err) { if (CC.quiet(err) && !silent) toast(err.message, "err"); }
  }

  $("rangeSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-days]");
    if (!b) return;
    ui.days = Number(b.dataset.days);
    localStorage.setItem("cc_days", String(ui.days));
    syncSegs();
    loadOverview();
  });
  $("eqModeSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-mode]");
    if (!b) return;
    ui.eqMode = b.dataset.mode;
    localStorage.setItem("cc_eqmode", ui.eqMode);
    syncSegs();
    drawOverviewCharts();
  });
  function syncSegs() {
    CC.qsa("#rangeSeg .seg-btn").forEach((b) => b.classList.toggle("active", Number(b.dataset.days) === ui.days));
    CC.qsa("#eqModeSeg .seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.mode === ui.eqMode));
  }
  syncSegs();

  /* =================================================================== */
  /*  STRATEGIES (EA CONTROL)                                             */
  /* =================================================================== */
  const eaStatus = (ea) => (ea.paused ? "paused" : ea.online_charts > 0 ? "live" : "standby");

  async function loadEas() {
    try {
      const needSpark = Date.now() - ui.ea.sparkTs > 120000;
      const [data, tr] = await Promise.all([api("api/eas"), needSpark ? api("api/trades?days=90&limit=3000&enrich=false") : Promise.resolve(null)]);
      if (tr) {
        const by = {};
        CC.sortBy(tr.trades || [], "exit_epoch", "asc").forEach((t) => {
          const arr = (by[t.magic] = by[t.magic] || [0]);
          arr.push(arr[arr.length - 1] + t.net_profit);
        });
        ui.ea.spark = by;
        ui.ea.sparkTs = Date.now();
      }
      ui.ea.data = data;
      ui.last.eas = Date.now();
      renderEas();
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  }

  function renderEas() {
    const data = ui.ea.data;
    if (!data) return;
    const all = data.eas.filter((e) => e.controllable);
    const counts = { live: 0, paused: 0, standby: 0 };
    all.forEach((e) => counts[eaStatus(e)]++);
    const open = all.reduce((s, e) => s + (e.open_positions || 0), 0);
    const flo = all.reduce((s, e) => s + (e.floating_pnl || 0), 0);
    $("eaSummary").innerHTML = [
      ["Strategies", all.length, "registered EAs", ""],
      ["Live", counts.live, "attached & trading", counts.live ? "pos" : ""],
      ["Paused", counts.paused, data.global_paused ? "global pause active" : "entries blocked", counts.paused ? "warn" : ""],
      ["Standby", counts.standby, "no live chart", ""],
      ["Open positions", open, "across all EAs", ""],
      ["Floating P&L", fmtMoney(flo, true), "unrealized", pnlClass(flo)],
    ].map(([l, v, s, c]) => `<div class="sum-item"><span>${l}</span><b class="${c}">${v}</b><small>${s}</small></div>`).join("");

    const f = ui.ea.filter, q = ui.ea.search.toLowerCase();
    const list = all.filter((e) => {
      const st = eaStatus(e);
      if (f === "open" ? !(e.open_positions > 0) : f !== "all" && st !== f) return false;
      if (q && !`${e.label} ${e.family} ${e.regime} ${e.magic} ${e.name}`.toLowerCase().includes(q)) return false;
      return true;
    });
    const html = list.map((ea) => {
      const st = ea.stats || {}, status = eaStatus(ea);
      const badge = status === "paused" ? CC.badge("PAUSED", "warn")
        : status === "live" ? CC.badge(`LIVE · ${ea.online_charts} chart${ea.online_charts > 1 ? "s" : ""}`, "ok") : CC.badge("STANDBY", "muted");
      const pills = (ea.instances || []).map((h) => {
        const tf = (h.tf || "").replace("PERIOD_", "");
        const sub = h.detail || h.reason || h.status;
        const sp = h.spread_pips != null ? ` · ${Number(h.spread_pips).toFixed(1)}p` : "";
        return `<span class="pill ${h.online ? "" : "stale"}" title="${esc(sub)}">${esc(h.symbol)} ${esc(tf)}${sp} · ${esc(h.status)}${h.online ? "" : " (stale)"}</span>`;
      }).join("") || `<span class="pill none">Not attached to any live chart yet</span>`;
      const liveHint = (ea.instances || []).map((h) => h.detail).find(Boolean);
      const btn = ea.individually_paused
        ? `<button class="btn btn-success btn-sm" data-ea-act="resume" data-magic="${ea.magic}"><svg class="ic ic-sm"><use href="#i-play"/></svg>Resume</button>`
        : `<button class="btn btn-soft-warn btn-sm" data-ea-act="pause" data-magic="${ea.magic}"><svg class="ic ic-sm"><use href="#i-pause"/></svg>Pause EA</button>`;
      const sp = ui.ea.spark[ea.magic];
      return `<div class="ea-card ${status}">
        <div class="ea-card-top"><div><h4>${esc(ea.label)}</h4><div class="ea-meta mono">Magic ${ea.magic} · ${esc(ea.default_tf)}</div></div>${badge}</div>
        <div><span class="fam-chip">${esc(ea.family)}</span></div>
        <div class="ea-regime">${esc(ea.regime)}</div>
        <div class="ea-stats">
          <div><span>Trades</span><strong>${st.trades || 0}</strong></div>
          <div><span>Win rate</span><strong>${st.trades ? st.win_rate + "%" : "--"}</strong></div>
          <div><span>Profit factor</span><strong>${st.trades ? st.profit_factor : "--"}</strong></div>
          <div><span>Net P&amp;L</span><strong class="${pnlClass(st.net_pnl)}">${fmtMoney(st.net_pnl || 0, true)}</strong></div>
          <div><span>Open / Risk</span><strong>${ea.open_positions} / <span class="neg">${ea.open_risk_usd ? fmtMoney(-ea.open_risk_usd, false, 0) : "$0"}</span></strong></div>
          <div><span>Floating</span><strong class="${pnlClass(ea.floating_pnl)}">${fmtMoney(ea.floating_pnl || 0, true)}</strong></div>
        </div>
        <div class="ea-spark-row">${Charts.spark(sp, { w: 260, h: 34 })}</div>
        <div class="ea-pills">${pills}</div>
        ${liveHint ? `<div class="muted sm mono" style="font-size:11px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap" title="${esc(liveHint)}">${esc(liveHint)}</div>` : ""}
        <div class="ea-actions">
          <div class="action-group">
            <button class="btn btn-ghost btn-xs" data-ea-nav="analytics" data-magic="${ea.magic}">Stats</button>
            <button class="btn btn-ghost btn-xs" data-ea-nav="journal" data-magic="${ea.magic}">Trades</button>
          </div>
          ${btn}
        </div>
      </div>`;
    }).join("") || `<div class="empty-state" style="grid-column:1/-1"><svg class="ic"><use href="#i-controls"/></svg><div>No strategies match the filter</div></div>`;
    if (ui.ea.html !== html) { $("eaCardsGrid").innerHTML = html; ui.ea.html = html; }
    $("pauseAllBtn").disabled = !data.bridge_online;
    $("resumeAllBtn").disabled = !data.bridge_online;
  }

  $("eaFilterSeg").addEventListener("click", (e) => {
    const b = e.target.closest("button[data-f]");
    if (!b) return;
    ui.ea.filter = b.dataset.f;
    CC.qsa("#eaFilterSeg .seg-btn").forEach((x) => x.classList.toggle("active", x === b));
    renderEas();
  });
  $("eaSearch").addEventListener("input", () => { ui.ea.search = $("eaSearch").value.trim(); renderEas(); });

  $("eaCardsGrid").addEventListener("click", async (e) => {
    const nav = e.target.closest("button[data-ea-nav]");
    if (nav) {
      const m = nav.dataset.magic;
      if (nav.dataset.eaNav === "analytics") CC.pages.analytics.openForStrategy(m);
      else CC.pages.journal.openWithFilter({ magic: m });
      return;
    }
    const btn = e.target.closest("button[data-ea-act]");
    if (!btn) return;
    const act = btn.dataset.eaAct, magic = Number(btn.dataset.magic);
    btn.disabled = true;
    try {
      const r = await api(`api/eas/${magic}/${act}`, { method: "POST" });
      toast(r.message || `EA ${act}d`, "ok");
      await loadEas();
      setTimeout(loadEas, 1100);
    } catch (err) { toast(err.message, "err"); btn.disabled = false; }
  });

  async function pauseAll() {
    if (!(await CC.confirm("Pause all EAs", "Block new entries across ALL Expert Advisors? Open trades keep managing SL/TP/BE/trailing.", "Pause all", "btn-warn"))) return;
    try { const r = await api("api/eas/pause-all", { method: "POST" }); toast(r.message || "All EAs paused", "ok"); loadEas(); setTimeout(loadEas, 1100); } catch (err) { toast(err.message, "err"); }
  }
  async function resumeAll() {
    try { const r = await api("api/eas/resume-all", { method: "POST" }); toast(r.message || "All EAs resumed", "ok"); loadEas(); setTimeout(loadEas, 1100); } catch (err) { toast(err.message, "err"); }
  }
  $("pauseAllBtn").addEventListener("click", pauseAll);
  $("resumeAllBtn").addEventListener("click", resumeAll);
  $("bannerResumeBtn").addEventListener("click", resumeAll);
  if ($("heroPauseToggle")) $("heroPauseToggle").addEventListener("click", () => {
    if ($("heroPauseToggle").dataset.paused === "1") resumeAll();
    else pauseAll();
  });

  /* =================================================================== */
  /*  TRADE DESK                                                          */
  /* =================================================================== */
  function composeOrderType() {
    const t = ui.orderKind === "MARKET" ? "MARKET" : `${ui.tradeSide}_${ui.orderKind}`;
    $("tdOrderType").value = t;
    return t;
  }
  function setSide(side) {
    ui.tradeSide = side;
    $("sideBuyBtn").classList.toggle("active", side === "BUY");
    $("sideSellBtn").classList.toggle("active", side === "SELL");
    updateTradeCalc();
  }
  function setKind(kind) {
    ui.orderKind = kind;
    CC.qsa("#tdOrderTypeSeg .seg-btn").forEach((b) => b.classList.toggle("active", b.dataset.ot === kind));
    $("tdEntryWrap").classList.toggle("hidden", kind === "MARKET");
    updateTradeCalc();
  }
  $("sideBuyBtn").addEventListener("click", () => setSide("BUY"));
  $("sideSellBtn").addEventListener("click", () => setSide("SELL"));
  $("tdOrderTypeSeg").addEventListener("click", (e) => { const b = e.target.closest("button[data-ot]"); if (b) setKind(b.dataset.ot); });
  $("tdLotMode").addEventListener("change", () => {
    const risk = $("tdLotMode").value === "RISK_PCT";
    $("tdRiskWrap").classList.toggle("hidden", !risk);
    $("tdLotsWrap").classList.toggle("hidden", risk);
    $("riskChips").classList.toggle("hidden", !risk);
    updateTradeCalc();
  });
  $("riskChips").addEventListener("click", (e) => { const c = e.target.closest("[data-risk]"); if (c) { $("tdRiskPct").value = c.dataset.risk; updateTradeCalc(); } });
  $("rrChips").addEventListener("click", (e) => { const c = e.target.closest("[data-rr]"); if (c) { $("tdTpRR").value = c.dataset.rr; $("tdTpPrice").value = ""; updateTradeCalc(); } });
  ["tdSymbol", "tdRiskPct", "tdLots", "tdSlPips", "tdSlPrice", "tdTpRR", "tdTpPrice", "tdEntryPrice"].forEach((id) => $(id).addEventListener("input", updateTradeCalc));
  $("tdSymbol").addEventListener("change", () => renderQuotes((S.live && S.live.quotes) || [], true));

  function fmtFxHtml(val, digits) {
    if (val === null || val === undefined || Number.isNaN(Number(val))) return "--";
    const s = Number(val).toFixed(digits);
    if (digits === 5 || digits === 3) {
      // Standard FX fractional pipette: e.g. 1.08 + [34] + ^8
      return `${esc(s.slice(0, -3))}<span class="fx-big">${esc(s.slice(-3, -1))}</span><sup>${esc(s.slice(-1))}</sup>`;
    }
    if (digits === 2 && s.length >= 4) {
      return `${esc(s.slice(0, -3))}<span class="fx-big">${esc(s.slice(-3))}</span>`;
    }
    return `<span class="fx-big">${esc(s)}</span>`;
  }

  let lastTicketLevels = { sym: "", entry: null, sl: null, tp: null };
  function drawTickChart() {
    if (S.activeTab !== "trade") return;
    const sym = $("tdSymbol").value;
    const info = S.symInfo[sym];
    const dp = info ? info.digits : 5;
    const pts = (ui.ticks[sym] || []).slice();
    setText("tdChartSym", sym ? `${sym} · Live tick tape` : "Live tick tape");
    const showLvls = $("tdShowLevels") && $("tdShowLevels").checked;
    const hlines = [];
    if (showLvls && lastTicketLevels.sym === sym) {
      if (lastTicketLevels.tp) hlines.push({ y: lastTicketLevels.tp, color: css("--pos"), label: `TP ${lastTicketLevels.tp.toFixed(dp)}` });
      if (lastTicketLevels.entry) hlines.push({ y: lastTicketLevels.entry, color: css("--accent"), dash: [2, 3], label: `ENTRY ${lastTicketLevels.entry.toFixed(dp)}` });
      if (lastTicketLevels.sl) hlines.push({ y: lastTicketLevels.sl, color: css("--neg"), label: `SL ${lastTicketLevels.sl.toFixed(dp)}` });
    }
    if (info && pts.length === 1) pts.unshift([pts[0][0] - 1000, pts[0][1]]);
    setText("tdChartSub", pts.length >= 2
      ? `${pts.length} live ticks · Bid ${info ? info.bid.toFixed(dp) : "--"} · Ask ${info ? info.ask.toFixed(dp) : "--"} · Spread ${info ? info.spread.toFixed(1) + "p" : "--"}`
      : "Collecting live ticks from MT5 bridge…");
    Charts.line("tdTickChart", {
      series: [{ name: `${sym} Bid`, points: pts, color: css("--accent"), fill: true, width: 1.9 }],
      hlines,
      includeHlinesInRange: showLvls && hlines.length > 0,
      yFmt: (v) => Number(v).toFixed(dp),
      xFmt: (v) => new Date(v).toISOString().slice(11, 19),
      tipTitle: (v) => new Date(v).toISOString().slice(11, 19) + " UTC",
      emptyText: "Waiting for 2+ live ticks…",
    });
  }
  if ($("tdShowLevels")) $("tdShowLevels").addEventListener("change", drawTickChart);

  function updateTradeCalc() {
    const sym = $("tdSymbol").value;
    const info = S.symInfo[sym];
    const side = ui.tradeSide;
    const digits = info ? info.digits : 5;
    if (info) {
      $("tdSellPrice").innerHTML = fmtFxHtml(info.bid, digits);
      $("tdBuyPrice").innerHTML = fmtFxHtml(info.ask, digits);
      setText("tdSpread", `${info.spread.toFixed(1)}p`);
      setText("selectedQuoteBadge", `${sym} · Bid ${info.bid.toFixed(digits)} / Ask ${info.ask.toFixed(digits)}`);
    } else {
      $("tdSellPrice").textContent = "--"; $("tdBuyPrice").textContent = "--"; setText("tdSpread", "--");
      setText("selectedQuoteBadge", `${sym || "--"} (waiting for quote)`);
    }
    const kind = ui.orderKind;
    const entry = kind === "MARKET" ? (info ? (side === "BUY" ? info.ask : info.bid) : null) : CC.num($("tdEntryPrice").value) || null;
    const slPips = CC.num($("tdSlPips").value) || 0;
    const pip = info ? info.pip : null;
    let sl = CC.num($("tdSlPrice").value) || null;
    if (!sl && entry && pip && slPips > 0) sl = side === "BUY" ? entry - slPips * pip : entry + slPips * pip;
    const dist = entry && sl ? Math.abs(entry - sl) : null;
    const rr = CC.num($("tdTpRR").value) || 0;
    let tp = CC.num($("tdTpPrice").value) || null;
    if (!tp && entry && dist && rr > 0) tp = side === "BUY" ? entry + dist * rr : entry - dist * rr;
    const slWrong = entry && sl && (side === "BUY" ? sl >= entry : sl <= entry);
    const tpWrong = entry && tp && (side === "BUY" ? tp <= entry : tp >= entry);
    const eff = entry && sl && tp && dist ? Math.abs(tp - entry) / dist : null;
    const fmt = (v) => (v ? v.toFixed(digits) : "--");

    lastTicketLevels = { sym, entry, sl, tp };
    drawTickChart();

    const eq = Number((S.live && S.live.account && S.live.account.equity) || 0);
    const risk = CC.num($("tdRiskPct").value) || 0;
    const riskMode = $("tdLotMode").value === "RISK_PCT";
    const riskUsd = eq > 0 && risk > 0 ? (eq * risk) / 100 : null;
    const rewUsd = riskUsd && eff ? riskUsd * eff : null;
    setText("calcRisk", riskMode ? (riskUsd ? `-${fmtMoney(riskUsd)}${rewUsd ? " / +" + fmtMoney(rewUsd) : ""}` : `${risk}%`) : `${Number($("tdLots").value || 0).toFixed(2)} lots (fixed)`);
    setText("calcSL", sl ? `${fmt(sl)}${dist && pip ? ` · ${(dist / pip).toFixed(1)}p` : ""}${slWrong ? " ⚠" : ""}` : "--", slWrong ? "neg" : "");
    setText("calcTP", tp ? `${fmt(tp)}${tpWrong ? " ⚠" : ""}` : "--", tpWrong ? "neg" : "");
    setText("calcRR", eff ? `1 : ${eff.toFixed(2)}` : "--", eff && eff < 1 ? "warn" : eff && eff >= 2 ? "pos" : "");

    // Sync active preset chips
    CC.qsa("#riskChips .chip").forEach((c) => c.classList.toggle("active", Math.abs(Number(c.dataset.risk) - risk) < 1e-6));
    CC.qsa("#rrChips .chip").forEach((c) => c.classList.toggle("active", !CC.num($("tdTpPrice").value) && Math.abs(Number(c.dataset.rr) - rr) < 1e-6));

    // Visual SL — Entry — TP ruler
    const ruler = $("ticketRuler");
    if (ruler) {
      const lossShare = eff ? Math.max(12, Math.min(88, (1 / (1 + eff)) * 100)) : 33;
      $("trLossBar").style.width = `${lossShare.toFixed(1)}%`;
      $("trGainBar").style.width = `${(100 - lossShare).toFixed(1)}%`;
      $("trSlLbl").textContent = sl ? `SL ${fmt(sl)}` : "SL --";
      $("trEnLbl").textContent = entry ? `Entry ${fmt(entry)}` : "Entry --";
      $("trTpLbl").textContent = tp ? `TP ${fmt(tp)}` : "TP --";
    }

    const btn = $("submitTradeBtn");
    btn.className = `btn btn-lg btn-block ${side === "BUY" ? "buy" : "sell"}`;
    const label = `${side === "BUY" ? "Buy" : "Sell"} ${sym || ""} · ${kind === "MARKET" ? "Market" : kind.charAt(0) + kind.slice(1).toLowerCase()}`;
    if (btn.textContent !== label) btn.textContent = label;
    composeOrderType();
  }

  $("tradeForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const payload = {
      symbol: $("tdSymbol").value, side: ui.tradeSide, order_type: composeOrderType(), lot_mode: $("tdLotMode").value,
      lots: Number($("tdLots").value || 0.01), risk_pct: Number($("tdRiskPct").value || 0.5),
      entry_price: Number($("tdEntryPrice").value || 0), sl_price: Number($("tdSlPrice").value || 0), sl_pips: Number($("tdSlPips").value || 0),
      tp_price: Number($("tdTpPrice").value || 0), tp_rr: Number($("tdTpRR").value || 0), comment: $("tdComment").value.trim() || "Dash_Manual",
    };
    if (payload.order_type !== "MARKET" && !payload.entry_price) { toast("Enter a pending entry price for Limit/Stop orders.", "err"); $("tdEntryPrice").focus(); return; }
    if (!payload.sl_price && !payload.sl_pips) {
      if (!(await CC.confirm("No stop loss", "This order has no stop loss. Continue without protection?", "Send without SL", "btn-danger"))) return;
    }
    const size = payload.lot_mode === "RISK_PCT" ? `${payload.risk_pct}% risk` : `${payload.lots} lots`;
    const ok = await CC.confirm("Execute manual trade", `Send ${payload.order_type} ${payload.side} on ${payload.symbol} (${size}) to MT5?`, `Send ${payload.side}`, payload.side === "BUY" ? "btn-success" : "btn-danger");
    if (!ok) return;
    const b = $("submitTradeBtn");
    b.disabled = true;
    try {
      const r = await api("api/trade/place", { method: "POST", body: payload });
      toast(r.message || "Trade executed", "ok");
      loadOverview(true);
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
    finally { b.disabled = false; }
  });

  $("flattenConfirmInput").addEventListener("input", () => { $("flattenAllBtn").disabled = $("flattenConfirmInput").value.trim().toUpperCase() !== "FLATTEN"; });
  $("flattenAllBtn").addEventListener("click", async () => {
    const txt = $("flattenConfirmInput").value.trim();
    if (txt.toUpperCase() !== "FLATTEN") return;
    if (!(await CC.confirm("EMERGENCY FLATTEN", "This immediately closes ALL open positions and cancels ALL pending orders across the account!", "FLATTEN ALL", "btn-danger"))) return;
    try {
      const r = await api("api/emergency/flatten", { method: "POST", body: { confirm: txt, magic: 0 } });
      $("flattenConfirmInput").value = "";
      $("flattenAllBtn").disabled = true;
      toast(r.message || "Account flattened", "ok");
      loadOverview(true);
    } catch (err) { if (CC.quiet(err)) toast(err.message, "err"); }
  });

  /* =================================================================== */
  /*  COMMAND PALETTE                                                     */
  /* =================================================================== */
  const pal = { items: [], sel: 0 };
  function paletteItems() {
    const items = TAB_ORDER.map((t, i) => ({ group: "Go to", label: TABS[t].title, icon: TABS[t].icon, hint: String(i + 1), run: () => go(t) }));
    items.push(
      { group: "Actions", label: "Pause all EAs", icon: "i-pause", run: pauseAll },
      { group: "Actions", label: "Resume all EAs", icon: "i-play", run: resumeAll },
      { group: "Actions", label: "Refresh current page", icon: "i-refresh", hint: "R", run: refreshActive },
      { group: "Actions", label: "Toggle light / dark theme", icon: "i-moon", hint: "T", run: toggleTheme },
      { group: "Actions", label: "Toggle compact density", icon: "i-layers", run: toggleDensity },
      { group: "Actions", label: "Collapse / expand sidebar", icon: "i-chev-left", hint: "[", run: () => setCollapsed(!document.body.classList.contains("sb-collapsed")) },
      { group: "Actions", label: "Keyboard shortcuts", icon: "i-keyboard", hint: "?", run: () => openModal("helpModal") },
      { group: "Actions", label: "Sign out", icon: "i-logout", run: () => $("logoutBtn").click() },
    );
    if (S.workspaces.length > 1) S.workspaces.forEach((w) => items.push({ group: "Workspace", label: `Switch to ${w.label}`, icon: "i-layers", hint: w.id === S.workspace ? "current" : "", run: () => switchWorkspace(w.id) }));
    ((S.live && S.live.positions) || []).forEach((p) => items.push({
      group: "Open Positions",
      label: `Inspect #${p.ticket} · ${p.symbol} ${p.side} (${p.strategy_label || p.strategy})`,
      icon: "i-activity",
      hint: `${fmtR(p.current_r)} · ${fmtMoney(p.profit, true)}`,
      run: () => window.Inspector && Inspector.openPosition(p.ticket),
    }));
    ((S.live && S.live.quotes) || []).forEach((q) => items.push({ group: "Trade", label: `Trade ${q.symbol}`, icon: "i-trade", hint: String(q.bid), run: () => openTicket(q.symbol) }));
    return items;
  }
  function score(label, q) {
    const l = label.toLowerCase();
    if (l.startsWith(q)) return 3;
    if (l.includes(q)) return 2;
    let i = 0;
    for (const c of l) if (c === q[i]) i++;
    return i === q.length ? 1 : 0;
  }
  function renderPalette() {
    const q = $("cmdkInput").value.trim().toLowerCase();
    let items = paletteItems();
    if (q) items = items.map((it) => ({ it, s: score(`${it.group} ${it.label}`, q) })).filter((x) => x.s > 0).sort((a, b) => b.s - a.s).map((x) => x.it);
    pal.items = items;
    pal.sel = Math.min(pal.sel, Math.max(0, items.length - 1));
    let last = "", html = "";
    items.forEach((it, i) => {
      if (it.group !== last) { html += `<div class="pal-group">${esc(it.group)}</div>`; last = it.group; }
      html += `<div class="pal-item ${i === pal.sel ? "sel" : ""}" data-i="${i}" role="option"><svg class="ic"><use href="#${it.icon}"/></svg><span>${esc(it.label)}</span>${it.hint ? `<small>${esc(it.hint)}</small>` : ""}</div>`;
    });
    $("cmdkList").innerHTML = html || `<div class="pal-empty">No matching commands</div>`;
    const sel = $("cmdkList").querySelector(".pal-item.sel");
    if (sel) sel.scrollIntoView({ block: "nearest" });
  }
  function openModal(id) {
    $(id).classList.remove("hidden");
    if (id === "cmdkModal") { pal.sel = 0; $("cmdkInput").value = ""; renderPalette(); setTimeout(() => $("cmdkInput").focus(), 20); }
  }
  function closeAllModals() {
    CC.qsa(".modal-backdrop").forEach((m) => {
      if (m.id === "confirmModal" && !m.classList.contains("hidden")) $("modalCancelBtn").click();
      else m.classList.add("hidden");
    });
  }
  function runPalette(i) {
    const it = pal.items[i];
    if (!it) return;
    closeAllModals();
    setTimeout(() => it.run(), 10);
  }
  $("cmdkBtn").addEventListener("click", () => openModal("cmdkModal"));
  $("cmdkInput").addEventListener("input", () => { pal.sel = 0; renderPalette(); });
  $("cmdkInput").addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown") { e.preventDefault(); pal.sel = Math.min(pal.items.length - 1, pal.sel + 1); renderPalette(); }
    else if (e.key === "ArrowUp") { e.preventDefault(); pal.sel = Math.max(0, pal.sel - 1); renderPalette(); }
    else if (e.key === "Enter") { e.preventDefault(); runPalette(pal.sel); }
  });
  $("cmdkList").addEventListener("click", (e) => { const it = e.target.closest(".pal-item"); if (it) runPalette(Number(it.dataset.i)); });
  $("cmdkList").addEventListener("mousemove", (e) => {
    const it = e.target.closest(".pal-item");
    if (it && Number(it.dataset.i) !== pal.sel) { pal.sel = Number(it.dataset.i); CC.qsa(".pal-item", $("cmdkList")).forEach((x) => x.classList.toggle("sel", x === it)); }
  });
  ["cmdkModal", "helpModal", "confirmModal", "modifyModal"].forEach((id) => $(id).addEventListener("mousedown", (e) => { if (e.target === $(id)) { if (id === "confirmModal") $("modalCancelBtn").click(); else $(id).classList.add("hidden"); } }));
  $("helpBtn").addEventListener("click", () => openModal("helpModal"));
  $("helpCloseBtn").addEventListener("click", () => $("helpModal").classList.add("hidden"));
  $("modalCancelBtn").addEventListener("click", () => closeModalConfirm(false));
  $("modalOkBtn").addEventListener("click", () => closeModalConfirm(true));
  function closeModalConfirm(v) { CC.confirm.close && CC.confirm.close(v); }

  /* ---------------------------------------------------------- refresh */
  function refreshActive() {
    const b = $("refreshAllBtn");
    b.classList.add("spinning");
    if (S.activeTab === "overview") { ui.cal.ts = 0; }
    loadTab(S.activeTab);
    setTimeout(() => b.classList.remove("spinning"), 900);
  }
  $("refreshAllBtn").addEventListener("click", refreshActive);

  /* -------------------------------------------------------- shortcuts */
  document.addEventListener("keydown", (e) => {
    if ($("appShell").classList.contains("hidden")) return;
    const typing = /^(INPUT|SELECT|TEXTAREA)$/.test(document.activeElement.tagName) || document.activeElement.isContentEditable;
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") { e.preventDefault(); $("cmdkModal").classList.contains("hidden") ? openModal("cmdkModal") : $("cmdkModal").classList.add("hidden"); return; }
    if (e.key === "Escape") { closeAllModals(); closeSidebar(); return; }
    if (typing || CC.isModalOpen() || (window.Inspector && Inspector.isOpen()) || e.ctrlKey || e.metaKey || e.altKey) return;
    if (e.key >= "1" && e.key <= "6") go(TAB_ORDER[Number(e.key) - 1]);
    else if (e.key === "r" || e.key === "R") refreshActive();
    else if (e.key === "t" || e.key === "T") toggleTheme();
    else if (e.key === "[") setCollapsed(!document.body.classList.contains("sb-collapsed"));
    else if (e.key === "?") openModal("helpModal");
    else if (e.key === "/") {
      e.preventDefault();
      const target = { journal: "jrSearch", logs: "logSearchInput", controls: "eaSearch", trade: "quoteSearch" }[S.activeTab];
      if (target) $(target).focus(); else openModal("cmdkModal");
    }
  });

  /* ------------------------------------------------- clock & sessions */
  const SESSIONS = [["SYD", 21, 6], ["TYO", 0, 9], ["LON", 7, 16], ["NYC", 12, 21]];
  function tickClock() {
    const now = new Date();
    $("clockUtc").textContent = now.toISOString().slice(11, 19);
    const h = now.getUTCHours() + now.getUTCMinutes() / 60, dow = now.getUTCDay();
    const weekend = dow === 6 || (dow === 0 && h < 21) || (dow === 5 && h >= 21);
    const html = SESSIONS.map(([n, a, b]) => {
      const on = !weekend && (a < b ? h >= a && h < b : h >= a || h < b);
      return `<span class="sess ${on ? "on" : ""}">${n}</span>`;
    }).join("");
    const el = $("sessions");
    if (el.dataset.h !== html) { el.innerHTML = html; el.dataset.h = html; }
  }
  setInterval(tickClock, 1000);
  tickClock();

  /* -------------------------------------------------------- scheduler */
  setInterval(() => {
    if (document.hidden || $("appShell").classList.contains("hidden")) return;
    const now = Date.now();
    if (S.activeTab === "overview" && now - ui.last.overview > 30000) loadOverview(true);
    if (S.activeTab === "controls" && now - ui.last.eas > 10000) loadEas();
    if (S.live) updateConn();
  }, 3000);
  document.addEventListener("visibilitychange", () => { if (!document.hidden && !$("appShell").classList.contains("hidden")) { if (!ui.wsOpen) connectWebSocket(); loadTab(S.activeTab); } });
  let rz;
  window.addEventListener("resize", () => {
    clearTimeout(rz);
    rz = setTimeout(() => { if (window.innerWidth > 960) closeSidebar(); if (ui.cal.data) renderCalendar(ui.cal.data); }, 150);
  });

  /* -------------------------------------------------------------- init */
  (async function init() {
    try {
      const me = await api("api/auth/me");
      await showApp(me);
    } catch (_) { showLogin(); }
  })();
})();
