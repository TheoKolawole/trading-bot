/* Core utilities shared by all pages: state, formatting, API, toasts, modal, table helpers. */
(() => {
  "use strict";

  const CC = (window.CC = {
    state: {
      workspace: localStorage.getItem("tbot_workspace") || "ict",
      workspaces: [],
      live: null,
      overview: null,
      activeTab: "overview",
      ccy: "$",
      currency: "USD",
      symInfo: {},
    },
    pages: {},
    hooks: {},
  });
  const S = CC.state;

  const $ = (id) => document.getElementById(id);
  CC.$ = $;
  CC.qsa = (sel, root = document) => Array.from(root.querySelectorAll(sel));

  /* ------------------------------------------------------------ formatting */
  const CCY_SYMBOLS = { USD: "$", EUR: "€", GBP: "£", JPY: "¥", AUD: "A$", CAD: "C$", CHF: "CHF ", NZD: "NZ$" };
  CC.setCurrency = (code) => {
    if (!code) return;
    S.currency = code;
    S.ccy = CCY_SYMBOLS[code] || `${code} `;
  };

  CC.num = (v) => (v === null || v === undefined || v === "" || Number.isNaN(Number(v)) ? null : Number(v));

  CC.fmtMoney = (v, sign = false, dp = 2) => {
    const n = CC.num(v);
    if (n === null) return "--";
    const s = Math.abs(n).toLocaleString(undefined, { minimumFractionDigits: dp, maximumFractionDigits: dp });
    if (n < 0) return `-${S.ccy}${s}`;
    return sign && n > 0 ? `+${S.ccy}${s}` : `${S.ccy}${s}`;
  };
  CC.fmtMoneyCompact = (v) => {
    const n = CC.num(v);
    if (n === null) return "--";
    const a = Math.abs(n);
    const s = a >= 1e6 ? (a / 1e6).toFixed(2) + "M" : a >= 1e4 ? (a / 1e3).toFixed(1) + "k" : a.toLocaleString(undefined, { maximumFractionDigits: 0 });
    return `${n < 0 ? "-" : ""}${S.ccy}${s}`;
  };
  CC.fmtNum = (v, dp = 2) => {
    const n = CC.num(v);
    return n === null ? "--" : n.toLocaleString(undefined, { minimumFractionDigits: dp, maximumFractionDigits: dp });
  };
  CC.fmtR = (v, dp = 2, sign = true) => {
    const n = CC.num(v);
    if (n === null) return "--";
    return `${sign && n > 0 ? "+" : ""}${n.toFixed(dp)}R`;
  };
  CC.fmtPct = (v, dp = 1) => {
    const n = CC.num(v);
    return n === null ? "--" : `${n.toFixed(dp)}%`;
  };
  CC.pnlClass = (v) => {
    const n = Number(v || 0);
    return n > 0 ? "pos" : n < 0 ? "neg" : "";
  };
  CC.esc = (str) =>
    String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");

  CC.fmtDur = (sec) => {
    sec = Math.max(0, Math.round(Number(sec) || 0));
    if (sec < 60) return `${sec}s`;
    const m = Math.floor(sec / 60);
    if (m < 60) return `${m}m`;
    const h = Math.floor(m / 60);
    if (h < 24) return `${h}h ${String(m % 60).padStart(2, "0")}m`;
    const d = Math.floor(h / 24);
    return `${d}d ${h % 24}h`;
  };

  CC.fmtPx = (symbol, v) => {
    const n = CC.num(v);
    if (n === null) return "--";
    if (n === 0) return "0";
    const info = S.symInfo[symbol];
    if (info && Number.isFinite(info.digits)) return n.toFixed(info.digits);
    return String(n);
  };

  CC.isoToMs = (iso) => {
    if (!iso) return NaN;
    const t = Date.parse(String(iso).replace(" ", "T"));
    return t;
  };
  CC.fmtDateTime = (iso, withSec = false) => {
    if (!iso) return "--";
    return String(iso).slice(5, withSec ? 19 : 16).replace("T", " ").replace("Z", "");
  };
  CC.fmtDay = (ms) => new Date(ms).toLocaleDateString(undefined, { month: "short", day: "numeric", timeZone: "UTC" });
  CC.fmtTime = (ms) => new Date(ms).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "UTC" });
  CC.fmtDayTime = (ms) =>
    new Date(ms).toLocaleString(undefined, { month: "short", day: "numeric", hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "UTC" });
  CC.smartTimeFmt = (minMs, maxMs) => ((maxMs - minMs) < 36 * 3600 * 1000 ? CC.fmtTime : CC.fmtDay);

  CC.debounce = (fn, ms = 300) => {
    let t;
    return (...a) => {
      clearTimeout(t);
      t = setTimeout(() => fn(...a), ms);
    };
  };

  CC.badge = (text, kind = "muted") => `<span class="badge badge-${kind}">${CC.esc(text)}</span>`;
  CC.sideTag = (side) => `<span class="side-tag ${String(side).toUpperCase() === "BUY" ? "buy" : "sell"}">${CC.esc(side)}</span>`;
  CC.empty = (colspan, text, icon = "i-activity") =>
    `<tr data-empty="1"><td colspan="${colspan}" class="empty"><svg class="ic"><use href="#${icon}"/></svg><div>${CC.esc(text)}</div></td></tr>`;

  CC.exitBadge = (reason) => {
    const r = String(reason || "").toUpperCase();
    if (!r) return `<span class="muted">--</span>`;
    const kind = r.includes("TP") ? "ok" : r.includes("SL") && !r.includes("TRAIL") ? "real" : r.includes("BE") || r.includes("TRAIL") ? "demo" : "muted";
    return CC.badge(r, kind);
  };

  /* ------------------------------------------------------------------ toast */
  CC.toast = (msg, kind = "ok", ms = 4500) => {
    const stack = $("toastStack");
    if (!stack) return;
    const el = document.createElement("div");
    el.className = `toast ${kind}`;
    const icon = kind === "err" ? "i-alert" : kind === "warn" ? "i-alert" : "i-check";
    el.innerHTML = `<svg class="ic"><use href="#${icon}"/></svg><div class="t-msg"></div><button class="t-x" aria-label="Dismiss"><svg class="ic ic-sm"><use href="#i-x"/></svg></button>`;
    el.querySelector(".t-msg").textContent = msg;
    const close = () => {
      if (el._closed) return;
      el._closed = true;
      el.classList.add("out");
      setTimeout(() => el.remove(), 260);
    };
    el.querySelector(".t-x").addEventListener("click", close);
    stack.appendChild(el);
    while (stack.children.length > 4) stack.firstChild.remove();
    if (ms > 0) setTimeout(close, ms);
  };

  /* ------------------------------------------------------------ confirm modal */
  let modalResolve = null;
  let modalPrevFocus = null;
  function closeModal(result) {
    const m = $("confirmModal");
    m.classList.add("hidden");
    if (modalResolve) { const r = modalResolve; modalResolve = null; r(result); }
    if (modalPrevFocus && modalPrevFocus.focus) { try { modalPrevFocus.focus(); } catch (_) {} }
  }
  CC.confirm = (title, body, okLabel = "Confirm", okClass = "btn-primary") =>
    new Promise((resolve) => {
      if (modalResolve) closeModal(false);
      modalResolve = resolve;
      modalPrevFocus = document.activeElement;
      $("modalTitle").textContent = title;
      $("modalBody").textContent = body;
      const ok = $("modalOkBtn");
      ok.textContent = okLabel;
      ok.className = `btn ${okClass}`;
      const kind = okClass.includes("danger") ? "danger" : okClass.includes("warn") ? "warn" : okClass.includes("success") ? "success" : "";
      $("modalIcon").className = `modal-icon ${kind}`;
      $("confirmModal").classList.remove("hidden");
      setTimeout(() => (kind === "danger" ? $("modalCancelBtn") : ok).focus(), 30);
    });
  CC.confirm.close = closeModal;
  CC.isModalOpen = () => !!document.querySelector(".modal-backdrop:not(.hidden)");

  /* -------------------------------------------------------------------- api */
  CC.withWorkspace = (url) => {
    if (!S.workspace || url.includes("api/auth/")) return url;
    const sep = url.includes("?") ? "&" : "?";
    return `${url}${sep}workspace=${encodeURIComponent(S.workspace)}`;
  };

  CC.api = async (url, opts = {}) => {
    const reqUrl = CC.withWorkspace(url);
    const headers = { "X-Requested-With": "TradingDashboard", ...(opts.headers || {}) };
    const init = { credentials: "same-origin", ...opts, headers };
    if (opts.body && typeof opts.body !== "string") {
      headers["Content-Type"] = "application/json";
      init.body = JSON.stringify(opts.body);
    }
    const res = await fetch(reqUrl, init);
    if (res.status === 401 && !reqUrl.includes("api/auth/login")) {
      if (CC.hooks.onUnauthorized) CC.hooks.onUnauthorized();
      throw new Error("Session expired");
    }
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const detail = Array.isArray(data.detail) ? data.detail.map((d) => d.msg).join("; ") : data.detail;
      throw new Error(detail || data.message || `HTTP ${res.status}`);
    }
    return data;
  };
  CC.quiet = (err) => err && err.message !== "Session expired";

  /* ------------------------------------------------------------ table sync */
  /**
   * Flicker-free keyed table updater. `cellsFn(item)` returns [{h, cls, v}]:
   * h = innerHTML, cls = class for <td>, v = optional numeric to flash on change.
   */
  CC.syncRows = (tbody, items, keyFn, cellsFn, emptyHtml) => {
    if (!tbody) return;
    if (!items.length) {
      tbody.innerHTML = emptyHtml || "";
      return;
    }
    const existing = new Map();
    Array.from(tbody.children).forEach((tr) => {
      if (tr.dataset.key) existing.set(tr.dataset.key, tr);
      else tr.remove();
    });
    items.forEach((it, idx) => {
      const key = String(keyFn(it));
      const cells = cellsFn(it);
      let tr = existing.get(key);
      if (!tr) {
        tr = document.createElement("tr");
        tr.dataset.key = key;
        tr._c = [];
        cells.forEach(() => tr.appendChild(document.createElement("td")));
      } else existing.delete(key);
      cells.forEach((c, i) => {
        const td = tr.children[i];
        const prev = tr._c[i];
        if (!prev || prev.h !== c.h) td.innerHTML = c.h;
        const cls = c.cls || "";
        if (td.className !== cls) td.className = cls;
        if (prev && c.v !== undefined && prev.v !== undefined && c.v !== prev.v) {
          const f = c.v > prev.v ? "flash-up" : "flash-down";
          td.classList.remove("flash-up", "flash-down");
          void td.offsetWidth;
          td.classList.add(f);
        }
        tr._c[i] = { h: c.h, v: c.v };
      });
      const cur = tbody.children[idx];
      if (cur !== tr) tbody.insertBefore(tr, cur || null);
    });
    existing.forEach((tr) => tr.remove());
  };

  /** Click-to-sort on <th data-sort>; calls onChange({key, dir}). */
  CC.bindSort = (table, sortState, onChange) => {
    if (!table) return;
    const mark = () =>
      table.querySelectorAll("th[data-sort]").forEach((th) => {
        const on = th.dataset.sort === sortState.key;
        th.classList.toggle("sorted", on);
        th.classList.toggle("desc", on && sortState.dir === "desc");
      });
    table.querySelector("thead").addEventListener("click", (e) => {
      const th = e.target.closest("th[data-sort]");
      if (!th) return;
      const key = th.dataset.sort;
      if (sortState.key === key) sortState.dir = sortState.dir === "asc" ? "desc" : "asc";
      else { sortState.key = key; sortState.dir = "desc"; }
      mark();
      onChange(sortState);
    });
    mark();
  };
  CC.sortBy = (arr, key, dir, getter) => {
    const g = getter || ((x) => x[key]);
    const m = dir === "asc" ? 1 : -1;
    return arr.slice().sort((a, b) => {
      const va = g(a), vb = g(b);
      if (va === vb) return 0;
      if (va === null || va === undefined) return 1;
      if (vb === null || vb === undefined) return -1;
      return (typeof va === "string" ? va.localeCompare(vb) : va - vb) * m;
    });
  };

  /* --------------------------------------------------------------- strategy */
  CC.fillStrategySelects = (strategies, ids) => {
    ids.forEach((id) => {
      const sel = $(id);
      if (!sel) return;
      const prev = sel.value;
      sel.innerHTML = `<option value="">All strategies</option>` +
        strategies.map((st) => `<option value="${st.magic}">${CC.esc(st.label)} (${st.magic})</option>`).join("");
      if (prev && strategies.some((s) => String(s.magic) === prev)) sel.value = prev;
    });
  };

  CC.stat = (label, value, sub, cls = "") =>
    `<div class="kpi"><span class="kpi-label">${label}</span><b class="${cls}">${value}</b>${sub ? `<small>${sub}</small>` : ""}</div>`;
})();
