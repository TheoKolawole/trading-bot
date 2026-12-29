/* Zero-dependency, HiDPI, theme-aware, interactive canvas charts for the Command Center.
 * Exposes window.Charts = { line, bars, scatter, spark, redrawAll, dispose }
 * Institutional styling: dashed gridlines, right-edge value tags, horizontal level lines (SL/TP/Entry),
 * smooth hover crosshairs & glassmorphic snap tooltips.
 */
(() => {
  "use strict";

  const cssVar = (n) => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
  const isDark = () => document.documentElement.dataset.theme !== "light";
  const pal = () => ({
    text: cssVar("--text-2") || "#9aa5b8",
    dim: cssVar("--text-3") || "#647087",
    grid: cssVar("--chart-grid") || "rgba(255,255,255,.06)",
    zero: cssVar("--chart-zero") || "rgba(255,255,255,.26)",
    pos: cssVar("--pos") || "#00d48a",
    neg: cssVar("--neg") || "#f6465d",
    accent: cssVar("--accent") || "#3b82f6",
    warn: cssVar("--warn") || "#f5a524",
    surface: cssVar("--surface") || "#11141d",
    surface2: cssVar("--surface-2") || "#161a26",
    text1: cssVar("--text") || "#f1f5f9",
  });

  const FONT = '11px ui-monospace, "SF Mono", "Cascadia Mono", Menlo, Consolas, monospace';
  const FONT_BOLD = '600 10.5px ui-monospace, "SF Mono", "Cascadia Mono", Menlo, Consolas, monospace';
  const registry = new Map();

  function withAlpha(color, a) {
    const c = (color || "").trim();
    if (c.startsWith("#")) {
      let h = c.slice(1);
      if (h.length === 3) h = h.split("").map((x) => x + x).join("");
      const n = parseInt(h, 16);
      return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
    }
    const m = c.match(/rgba?\(([^)]+)\)/);
    if (m) {
      const p = m[1].split(",").map((s) => s.trim());
      return `rgba(${p[0]},${p[1]},${p[2]},${a})`;
    }
    return c;
  }

  function niceStep(range, target) {
    const raw = range / Math.max(1, target);
    const mag = Math.pow(10, Math.floor(Math.log10(raw || 1)));
    const norm = raw / mag;
    const f = norm < 1.5 ? 1 : norm < 3 ? 2 : norm < 7 ? 5 : 10;
    return f * mag;
  }

  function niceTicks(min, max, target = 5) {
    if (!(max > min)) max = min + 1;
    const step = niceStep(max - min, target);
    const start = Math.ceil(min / step) * step;
    const out = [];
    for (let v = start; v <= max + step * 1e-6; v += step) out.push(Math.abs(v) < step * 1e-9 ? 0 : v);
    return out;
  }

  function drawPill(ctx, x, y, text, bg, fg = "#ffffff") {
    ctx.save();
    ctx.font = FONT_BOLD;
    const tw = ctx.measureText(text).width;
    const pw = tw + 12, ph = 18;
    const rx = x, ry = y - ph / 2;
    ctx.fillStyle = bg;
    ctx.beginPath();
    if (ctx.roundRect) ctx.roundRect(rx, ry, pw, ph, 5);
    else ctx.rect(rx, ry, pw, ph);
    ctx.fill();
    ctx.fillStyle = fg;
    ctx.textAlign = "left";
    ctx.textBaseline = "middle";
    ctx.fillText(text, rx + 6, y + 0.5);
    ctx.restore();
  }

  class Base {
    constructor(canvas) {
      this.canvas = canvas;
      this.wrap = canvas.parentElement;
      this.cfg = null;
      this.hoverX = null;
      this.hoverY = null;
      this.tip = document.createElement("div");
      this.tip.className = "chart-tip hidden";
      this.wrap.appendChild(this.tip);
      this.ro = new ResizeObserver(() => this.draw());
      this.ro.observe(this.wrap);
      canvas.addEventListener("pointermove", (e) => {
        const r = canvas.getBoundingClientRect();
        this.hoverX = e.clientX - r.left;
        this.hoverY = e.clientY - r.top;
        this.draw();
      });
      canvas.addEventListener("pointerleave", () => {
        this.hoverX = this.hoverY = null;
        this.tip.classList.add("hidden");
        this.draw();
      });
    }
    prep() {
      const rect = this.wrap.getBoundingClientRect();
      const w = Math.floor(rect.width);
      const h = Math.floor(rect.height);
      if (w < 40 || h < 40) return null;
      const dpr = window.devicePixelRatio || 1;
      if (this.canvas.width !== Math.round(w * dpr) || this.canvas.height !== Math.round(h * dpr)) {
        this.canvas.width = Math.round(w * dpr);
        this.canvas.height = Math.round(h * dpr);
      }
      const ctx = this.canvas.getContext("2d");
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);
      ctx.font = FONT;
      return { ctx, w, h, p: pal() };
    }
    empty(g, text) {
      const { ctx, w, h, p } = g;
      ctx.fillStyle = p.dim;
      ctx.font = "12.5px system-ui, sans-serif";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(text || "No data yet", w / 2, h / 2);
      this.tip.classList.add("hidden");
    }
    showTip(html, x, y, w) {
      this.tip.innerHTML = html;
      this.tip.classList.remove("hidden");
      const tw = this.tip.offsetWidth;
      const th = this.tip.offsetHeight;
      let left = x + 16;
      if (left + tw > w - 6) left = x - tw - 16;
      left = Math.max(6, left);
      let top = Math.max(6, Math.min(y - th / 2, this.wrap.clientHeight - th - 6));
      this.tip.style.transform = `translate(${left}px, ${top}px)`;
    }
    set(cfg) { this.cfg = cfg; this.draw(); }
    dispose() { this.ro.disconnect(); this.tip.remove(); }
  }

  /* ------------------------------------------------------------------ LINE */
  class LineChart extends Base {
    draw() {
      const g = this.prep();
      if (!g || !this.cfg) return;
      const { ctx, w, h, p } = g;
      const c = this.cfg;
      const series = (c.series || []).filter((s) => s.points && s.points.length);
      const maxPts = Math.max(0, ...series.map((s) => s.points.length));
      if (maxPts < 2) return this.empty(g, c.emptyText);

      let xMin = Infinity, xMax = -Infinity, yMin = Infinity, yMax = -Infinity;
      series.forEach((s) => s.points.forEach(([x, y]) => {
        if (x < xMin) xMin = x; if (x > xMax) xMax = x;
        if (y < yMin) yMin = y; if (y > yMax) yMax = y;
      }));
      const hlines = (c.hlines || []).filter((hl) => Number.isFinite(hl.y));
      if (c.includeHlinesInRange) {
        hlines.forEach((hl) => { if (hl.y < yMin) yMin = hl.y; if (hl.y > yMax) yMax = hl.y; });
      }
      if (c.baseline !== undefined && c.baseline !== null) { yMin = Math.min(yMin, c.baseline); yMax = Math.max(yMax, c.baseline); }
      if (c.yMax !== undefined) yMax = Math.max(yMax, c.yMax);
      if (c.yMin !== undefined) yMin = Math.min(yMin, c.yMin);
      if (yMax === yMin) { yMax += 1; yMin -= 1; }
      const padY = (yMax - yMin) * 0.1;
      yMin -= padY; yMax += padY * (c.yMax !== undefined ? 0.25 : 1);
      if (xMax === xMin) xMax = xMin + 1;

      const yFmt = c.yFmt || ((v) => String(Math.round(v)));
      const yTicks = niceTicks(yMin, yMax, h < 200 ? 3 : 5);
      ctx.font = FONT;
      const lastPrimary = series[0].points[series[0].points.length - 1];
      const tagText = c.rightTag === false ? "" : yFmt(lastPrimary[1]);
      const rightAxisW = Math.ceil(Math.max(
        ...yTicks.map((v) => ctx.measureText(yFmt(v)).width),
        tagText ? ctx.measureText(tagText).width + 14 : 0
      )) + 16;

      const pad = { l: 10, r: Math.max(58, rightAxisW), t: 14, b: 26 };
      const cw = w - pad.l - pad.r;
      const ch = h - pad.t - pad.b;
      if (cw < 40 || ch < 30) return;
      const xOf = (x) => pad.l + ((x - xMin) / (xMax - xMin)) * cw;
      const yOf = (y) => pad.t + ch - ((y - yMin) / (yMax - yMin)) * ch;
      const tagClampedY = tagText ? Math.max(pad.t + 9, Math.min(pad.t + ch - 9, yOf(lastPrimary[1]))) : null;

      // dashed horizontal grid + right-aligned institutional Y axis (suppress tick label if colliding with live tag)
      ctx.lineWidth = 1;
      ctx.textBaseline = "middle";
      ctx.textAlign = "left";
      yTicks.forEach((v) => {
        const y = Math.round(yOf(v)) + 0.5;
        ctx.strokeStyle = p.grid;
        ctx.setLineDash([2, 4]);
        ctx.beginPath(); ctx.moveTo(pad.l, y); ctx.lineTo(pad.l + cw, y); ctx.stroke();
        ctx.setLineDash([]);
        if (tagClampedY === null || Math.abs(y - tagClampedY) >= 15) {
          ctx.fillStyle = p.dim;
          ctx.fillText(yFmt(v), pad.l + cw + 8, y);
        }
      });

      // x axis labels
      const xFmt = c.xFmt || ((v) => String(Math.round(v)));
      const nx = w < 420 ? 3 : w < 720 ? 4 : 6;
      ctx.textBaseline = "alphabetic";
      ctx.fillStyle = p.dim;
      for (let i = 0; i < nx; i++) {
        const xv = xMin + ((xMax - xMin) * i) / (nx - 1);
        let x = xOf(xv);
        ctx.textAlign = i === 0 ? "left" : i === nx - 1 ? "right" : "center";
        if (i === 0) x = pad.l;
        if (i === nx - 1) x = pad.l + cw;
        ctx.fillText(xFmt(xv), x, h - 7);
      }

      // zero / baseline
      if (c.baseline !== undefined && c.baseline !== null) {
        const y0 = Math.round(yOf(c.baseline)) + 0.5;
        ctx.strokeStyle = p.zero;
        ctx.setLineDash([4, 4]);
        ctx.beginPath(); ctx.moveTo(pad.l, y0); ctx.lineTo(pad.l + cw, y0); ctx.stroke();
        ctx.setLineDash([]);
      }

      // optional horizontal level lines (e.g. Entry / SL / TP on Trade Desk live tick chart)
      hlines.forEach((hl) => {
        const y = yOf(hl.y);
        if (y < pad.t - 2 || y > pad.t + ch + 2) return;
        const yr = Math.round(y) + 0.5;
        ctx.save();
        ctx.strokeStyle = hl.color || p.accent;
        ctx.lineWidth = hl.width || 1.2;
        ctx.setLineDash(hl.dash || [5, 4]);
        ctx.beginPath(); ctx.moveTo(pad.l, yr); ctx.lineTo(pad.l + cw, yr); ctx.stroke();
        ctx.setLineDash([]);
        if (hl.label) {
          ctx.font = FONT_BOLD;
          ctx.fillStyle = hl.color || p.accent;
          ctx.textAlign = "left";
          ctx.textBaseline = "bottom";
          ctx.fillText(hl.label, pad.l + 6, yr - 3);
        }
        ctx.restore();
      });

      // series area + line
      ctx.save();
      ctx.beginPath(); ctx.rect(pad.l, pad.t - 2, cw, ch + 4); ctx.clip();
      series.forEach((s, si) => {
        let col = s.color || p.accent;
        if (typeof col === "function") col = col(s.points);
        const trace = () => {
          ctx.beginPath();
          s.points.forEach(([x, y], i) => {
            const px = xOf(x), py = yOf(y);
            if (i === 0) ctx.moveTo(px, py);
            else if (s.step) { ctx.lineTo(px, yOf(s.points[i - 1][1])); ctx.lineTo(px, py); }
            else ctx.lineTo(px, py);
          });
        };
        if (s.fill) {
          trace();
          const baseY = c.baseline !== undefined && c.baseline !== null && s.fill === "baseline" ? yOf(c.baseline) : pad.t + ch;
          ctx.lineTo(xOf(s.points[s.points.length - 1][0]), baseY);
          ctx.lineTo(xOf(s.points[0][0]), baseY);
          ctx.closePath();
          const grad = ctx.createLinearGradient(0, pad.t, 0, pad.t + ch);
          grad.addColorStop(0, withAlpha(col, isDark() ? 0.24 : 0.16));
          grad.addColorStop(1, withAlpha(col, 0.0));
          ctx.fillStyle = grad; ctx.fill();
        }
        trace();
        ctx.strokeStyle = col;
        ctx.lineWidth = s.width || (si === 0 ? 2 : 1.35);
        ctx.lineJoin = "round";
        ctx.lineCap = "round";
        if (s.dash) ctx.setLineDash(s.dash);
        if (si === 0 && isDark()) {
          ctx.shadowColor = withAlpha(col, 0.35);
          ctx.shadowBlur = 8;
        }
        ctx.stroke();
        ctx.shadowBlur = 0;
        ctx.setLineDash([]);
      });
      ctx.restore();

      // last value dot + right-axis live price pill
      const primary = series[0];
      let pCol = primary.color || p.accent;
      if (typeof pCol === "function") pCol = pCol(primary.points);
      const lx = xOf(lastPrimary[0]), ly = yOf(lastPrimary[1]);
      ctx.fillStyle = withAlpha(pCol, 0.25);
      ctx.beginPath(); ctx.arc(lx, ly, 6.5, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = pCol;
      ctx.beginPath(); ctx.arc(lx, ly, 3.2, 0, Math.PI * 2); ctx.fill();

      if (tagText) {
        const clampedY = Math.max(pad.t + 9, Math.min(pad.t + ch - 9, ly));
        drawPill(ctx, pad.l + cw + 4, clampedY, tagText, pCol, "#04100b" === pCol ? "#fff" : (pCol === p.pos && isDark() ? "#04140d" : "#ffffff"));
      }

      // interactive hover crosshair
      if (this.hoverX !== null && this.hoverX >= pad.l && this.hoverX <= pad.l + cw) {
        const xv = xMin + ((this.hoverX - pad.l) / cw) * (xMax - xMin);
        const rows = [];
        let snapX = null;
        series.forEach((s) => {
          let lo = 0, hi = s.points.length - 1;
          while (hi - lo > 1) { const m = (lo + hi) >> 1; if (s.points[m][0] < xv) lo = m; else hi = m; }
          const pt = Math.abs(s.points[lo][0] - xv) <= Math.abs(s.points[hi][0] - xv) ? s.points[lo] : s.points[hi];
          if (snapX === null) snapX = pt[0];
          let col = s.color || p.accent;
          if (typeof col === "function") col = col(s.points);
          rows.push({ s, pt, col });
        });
        const sx = Math.round(xOf(snapX)) + 0.5;
        ctx.strokeStyle = p.zero; ctx.lineWidth = 1; ctx.setLineDash([3, 3]);
        ctx.beginPath(); ctx.moveTo(sx, pad.t); ctx.lineTo(sx, pad.t + ch); ctx.stroke(); ctx.setLineDash([]);
        rows.forEach((r) => {
          ctx.fillStyle = p.surface; ctx.strokeStyle = r.col; ctx.lineWidth = 2.2;
          ctx.beginPath(); ctx.arc(xOf(r.pt[0]), yOf(r.pt[1]), 4.5, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        });
        const head = c.tipTitle ? c.tipTitle(snapX, rows[0].pt) : xFmt(snapX);
        const body = rows.map((r) => `<div class="tip-row"><i style="background:${r.col}"></i><span>${r.s.name || ""}</span><b>${yFmt(r.pt[1])}</b></div>`).join("");
        this.showTip(`<div class="tip-head">${head}</div>${body}`, xOf(snapX), this.hoverY ?? 24, w);
      } else {
        this.tip.classList.add("hidden");
      }
    }
  }

  /* ------------------------------------------------------------------ BARS */
  class BarChart extends Base {
    draw() {
      const g = this.prep();
      if (!g || !this.cfg) return;
      const { ctx, w, h, p } = g;
      const c = this.cfg;
      const items = c.items || [];
      if (!items.length || !items.some((i) => i.value !== 0 || c.showZero)) return this.empty(g, c.emptyText);

      const vals = items.map((i) => i.value);
      let yMin = Math.min(0, ...vals), yMax = Math.max(0, ...vals);
      if (yMax === yMin) yMax = yMin + 1;
      const pr = (yMax - yMin) * 0.12;
      if (yMax > 0) yMax += pr;
      if (yMin < 0) yMin -= pr;
      const yFmt = c.yFmt || ((v) => String(Math.round(v)));
      const yTicks = niceTicks(yMin, yMax, h < 220 ? 3 : 4);
      ctx.font = FONT;
      const lblW = Math.max(...yTicks.map((v) => ctx.measureText(yFmt(v)).width));
      const pad = { l: Math.ceil(lblW) + 14, r: 8, t: 10, b: 24 };
      const cw = w - pad.l - pad.r;
      const ch = h - pad.t - pad.b;
      const yOf = (v) => pad.t + ch - ((v - yMin) / (yMax - yMin)) * ch;
      const slot = cw / items.length;
      const bw = Math.max(3, Math.min(c.maxBar || 34, slot * (c.barRatio || 0.68)));

      ctx.textBaseline = "middle"; ctx.textAlign = "right";
      yTicks.forEach((v) => {
        const y = Math.round(yOf(v)) + 0.5;
        ctx.strokeStyle = v === 0 ? p.zero : p.grid;
        ctx.lineWidth = 1;
        if (v !== 0) ctx.setLineDash([2, 4]);
        ctx.beginPath(); ctx.moveTo(pad.l, y); ctx.lineTo(w - pad.r, y); ctx.stroke();
        ctx.setLineDash([]);
        ctx.fillStyle = p.dim; ctx.fillText(yFmt(v), pad.l - 8, y);
      });

      let hoverIdx = -1;
      if (this.hoverX !== null && this.hoverX >= pad.l && this.hoverX <= w - pad.r) {
        hoverIdx = Math.max(0, Math.min(items.length - 1, Math.floor((this.hoverX - pad.l) / slot)));
      }
      if (hoverIdx >= 0) {
        ctx.fillStyle = isDark() ? "rgba(255,255,255,0.035)" : "rgba(15,23,42,0.04)";
        ctx.fillRect(pad.l + slot * hoverIdx, pad.t, slot, ch);
      }
      const y0 = yOf(0);
      const labelEvery = c.labelEvery || Math.max(1, Math.ceil(items.length / Math.max(2, Math.floor(cw / 48))));
      items.forEach((it, i) => {
        const x = pad.l + slot * i + (slot - bw) / 2;
        const y = yOf(it.value);
        const col = it.color || (typeof c.colorFn === "function" ? c.colorFn(it) : it.value >= 0 ? p.pos : p.neg);
        ctx.fillStyle = i === hoverIdx ? col : withAlpha(col, hoverIdx >= 0 ? 0.5 : 0.88);
        const top = Math.min(y, y0), hh = Math.max(1.5, Math.abs(y - y0));
        const r = Math.min(4, bw / 2);
        ctx.beginPath();
        if (ctx.roundRect) ctx.roundRect(x, top, bw, hh, it.value >= 0 ? [r, r, 0, 0] : [0, 0, r, r]);
        else ctx.rect(x, top, bw, hh);
        ctx.fill();
        if (i % labelEvery === 0 && it.label !== undefined) {
          ctx.fillStyle = i === hoverIdx ? p.text1 : p.dim;
          ctx.textAlign = "center"; ctx.textBaseline = "alphabetic";
          ctx.fillText(it.label, x + bw / 2, h - 7);
        }
      });
      if (hoverIdx >= 0) {
        const it = items[hoverIdx];
        const html = c.tipFmt ? c.tipFmt(it) : `<div class="tip-head">${it.label ?? ""}</div><div class="tip-row"><span>Value</span><b>${yFmt(it.value)}</b></div>`;
        this.showTip(html, pad.l + slot * hoverIdx + slot / 2, this.hoverY ?? 20, w);
      } else this.tip.classList.add("hidden");
    }
  }

  /* --------------------------------------------------------------- SCATTER */
  class ScatterChart extends Base {
    draw() {
      const g = this.prep();
      if (!g || !this.cfg) return;
      const { ctx, w, h, p } = g;
      const c = this.cfg;
      const pts = c.points || [];
      if (!pts.length) return this.empty(g, c.emptyText);
      const xMax = Math.max(c.xMin ?? 1.5, ...pts.map((q) => q.x)) * 1.05;
      const yMax = Math.max(c.yMin ?? 2.5, ...pts.map((q) => q.y)) * 1.05;
      const pad = { l: 40, r: 14, t: 12, b: 32 };
      const cw = w - pad.l - pad.r;
      const ch = h - pad.t - pad.b;
      const xOf = (v) => pad.l + (v / xMax) * cw;
      const yOf = (v) => pad.t + ch - (v / yMax) * ch;
      ctx.textBaseline = "middle"; ctx.textAlign = "right";
      niceTicks(0, yMax, 4).forEach((v) => {
        const y = Math.round(yOf(v)) + 0.5;
        ctx.strokeStyle = p.grid; ctx.setLineDash([2, 4]);
        ctx.beginPath(); ctx.moveTo(pad.l, y); ctx.lineTo(w - pad.r, y); ctx.stroke();
        ctx.setLineDash([]);
        ctx.fillStyle = p.dim; ctx.fillText(`${v}R`, pad.l - 8, y);
      });
      ctx.textBaseline = "alphabetic"; ctx.textAlign = "center";
      niceTicks(0, xMax, 5).forEach((v) => {
        const x = Math.round(xOf(v)) + 0.5;
        ctx.strokeStyle = p.grid; ctx.setLineDash([2, 4]);
        ctx.beginPath(); ctx.moveTo(x, pad.t); ctx.lineTo(x, pad.t + ch); ctx.stroke();
        ctx.setLineDash([]);
        ctx.fillStyle = p.dim; ctx.fillText(`${v}R`, x, h - 16);
      });
      ctx.fillStyle = p.text; ctx.textAlign = "center";
      ctx.fillText(c.xLabel || "", pad.l + cw / 2, h - 3);
      ctx.strokeStyle = withAlpha(p.neg, 0.5); ctx.setLineDash([4, 4]);
      const x1 = xOf(1);
      ctx.beginPath(); ctx.moveTo(x1, pad.t); ctx.lineTo(x1, pad.t + ch); ctx.stroke(); ctx.setLineDash([]);

      let near = null, best = 14;
      pts.forEach((q) => {
        const d = this.hoverX === null ? 1e9 : Math.hypot(xOf(q.x) - this.hoverX, yOf(q.y) - this.hoverY);
        if (d < best) { best = d; near = q; }
      });
      pts.forEach((q) => {
        const col = q.win ? p.pos : p.neg;
        ctx.beginPath();
        ctx.arc(xOf(q.x), yOf(q.y), q === near ? 6.5 : 4.2, 0, Math.PI * 2);
        ctx.fillStyle = withAlpha(col, q === near ? 1 : 0.72); ctx.fill();
        if (q === near) { ctx.strokeStyle = p.text1; ctx.lineWidth = 1.6; ctx.stroke(); }
      });
      if (near) this.showTip(near.tip, xOf(near.x), yOf(near.y), w);
      else this.tip.classList.add("hidden");
    }
  }

  function mount(Cls, canvasId, cfg) {
    const canvas = typeof canvasId === "string" ? document.getElementById(canvasId) : canvasId;
    if (!canvas) return null;
    let inst = registry.get(canvas);
    if (!inst || !(inst instanceof Cls)) {
      if (inst) inst.dispose();
      inst = new Cls(canvas);
      registry.set(canvas, inst);
    }
    inst.set(cfg);
    return inst;
  }

  /** Inline SVG sparkline (string). */
  function spark(values, opts = {}) {
    const w = opts.w || 96, h = opts.h || 28;
    const v = (values || []).filter((x) => Number.isFinite(x));
    if (v.length < 2) return `<svg class="spark" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><line x1="0" y1="${h / 2}" x2="${w}" y2="${h / 2}" stroke="var(--text-4)" stroke-dasharray="3 3" stroke-opacity=".55"/></svg>`;
    const min = Math.min(...v), max = Math.max(...v);
    const span = max - min || 1;
    const up = v[v.length - 1] >= v[0];
    const col = opts.color || (up ? "var(--pos)" : "var(--neg)");
    const pts = v.map((y, i) => [(i / (v.length - 1)) * (w - 4) + 2, h - 3 - ((y - min) / span) * (h - 6)]);
    const d = pts.map((q, i) => `${i ? "L" : "M"}${q[0].toFixed(1)},${q[1].toFixed(1)}`).join(" ");
    const last = pts[pts.length - 1];
    const id = "sg" + Math.random().toString(36).slice(2, 8);
    return `<svg class="spark" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" aria-hidden="true">
      <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${col}" stop-opacity=".28"/><stop offset="1" stop-color="${col}" stop-opacity="0"/></linearGradient></defs>
      <path d="${d} L${last[0].toFixed(1)},${h} L2,${h} Z" fill="url(#${id})"/>
      <path d="${d}" fill="none" stroke="${col}" stroke-width="1.75" stroke-linejoin="round" stroke-linecap="round"/>
      <circle cx="${last[0].toFixed(1)}" cy="${last[1].toFixed(1)}" r="2.5" fill="${col}"/></svg>`;
  }

  window.Charts = {
    line: (id, cfg) => mount(LineChart, id, cfg),
    bars: (id, cfg) => mount(BarChart, id, cfg),
    scatter: (id, cfg) => mount(ScatterChart, id, cfg),
    spark,
    redrawAll: () => registry.forEach((c) => c.draw()),
    dispose: (id) => {
      const canvas = typeof id === "string" ? document.getElementById(id) : id;
      const inst = registry.get(canvas);
      if (inst) { inst.dispose(); registry.delete(canvas); }
    },
  };
})();
