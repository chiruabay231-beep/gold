/* Drawing tools on the web chart, like the app's (TradingView-style): trend
 * lines, rays, horizontal / vertical lines, Fibonacci, patterns, long / short
 * positions, price range, volume profiles, shapes and text. Points are kept as
 * {t: UTC seconds, p: price} so drawings stay put across timeframes; they are
 * saved per symbol in this browser and painted inside the chart's render pass.
 * Each drawing carries its own look (line, fill, text, Fibonacci levels, the
 * timeframes it shows on), edited in the settings panel like TradingView's. */
(() => {
  "use strict";

  const COLORS = ["#2962ff", "#f23645", "#089981", "#ff9800", "#9c27b0", "#787b86", "#e8ecf3"];
  const TOOLS = {
    trendLine: { name: "Đường xu hướng", n: 2 },
    trendRay: { name: "Tia xu hướng", n: 2 },
    horizontalLine: { name: "Đường nằm ngang", n: 1 },
    horizontalRay: { name: "Tia nằm ngang", n: 1 },
    verticalLine: { name: "Đường thẳng đứng", n: 1 },
    fibRetracement: { name: "Fib thoái lui (OTE)", n: 2 },
    fibExtension: { name: "Fib mở rộng theo xu hướng", n: 3 },
    elliottImpulse: { name: "Sóng đẩy Elliott (1·2·3·4·5)", n: 6, labels: ["0", "1", "2", "3", "4", "5"] },
    elliottCorrection: { name: "Sóng điều chỉnh Elliott (A·B·C)", n: 4, labels: ["0", "A", "B", "C"] },
    headShoulders: { name: "Đầu và vai", n: 7, labels: ["", "Vai trái", "", "Đầu", "", "Vai phải", ""] },
    trianglePattern: { name: "Mô hình tam giác", n: 4, labels: ["A", "B", "C", "D"] },
    longPosition: { name: "Vị thế Mua", n: 2 },
    shortPosition: { name: "Vị thế Bán", n: 2 },
    fixedRangeVolume: { name: "Khối lượng phạm vi cố định", n: 2 },
    anchoredVolume: { name: "Khối lượng được neo", n: 1 },
    priceRange: { name: "Đo giá", n: 2 },
    brush: { name: "Cọ vẽ", n: -1 },
    rectangle: { name: "Hình chữ nhật", n: 2 },
    arrow: { name: "Mũi tên", n: 2 },
    ellipse: { name: "Hình elip", n: 2 },
    path: { name: "Đường dẫn", n: 12 },
    arrowMarker: { name: "Mũi tên đánh dấu", n: 2 },
    curve: { name: "Đường cong", n: 3 },
    text: { name: "Văn bản", n: 1 },
  };
  const LINE_TOOLS = ["trendLine", "trendRay", "horizontalLine", "horizontalRay", "verticalLine", "arrow"];
  const CATEGORIES = [
    ["Công cụ xu hướng", ["trendLine", "trendRay", "horizontalLine", "horizontalRay", "verticalLine"]],
    ["Gann và Fibonacci", ["fibRetracement", "fibExtension"]],
    ["Mô hình", ["elliottImpulse", "elliottCorrection", "headShoulders", "trianglePattern"]],
    ["Dự đoán và đo lường", ["longPosition", "shortPosition", "fixedRangeVolume", "anchoredVolume", "priceRange"]],
    ["Hình học", ["brush", "rectangle", "arrow", "ellipse", "path", "curve", "arrowMarker"]],
    ["Lưu ý", ["text"]],
  ];
  // Fibonacci levels: ICT's OTE (0.62–0.79) and targets below 0, like the app; the rest can be turned on.
  const FIB_LEVELS = [
    [1, true, "#787b86"], [0.886, false, "#787b86"], [0.79, true, "#f23645"], [0.705, true, "#089981"], [0.62, true, "#ff9800"],
    [0.5, true, "#4caf50"], [0.382, false, "#00bcd4"], [0.236, false, "#f23645"], [0, true, "#787b86"],
    [-0.27, true, "#2962ff"], [-0.62, true, "#9c27b0"], [-1, true, "#e91e63"], [-1.618, false, "#f23645"], [-2.618, false, "#9c27b0"],
  ];
  const FIB_EXT_LEVELS = [
    [0, true, "#787b86"], [0.382, false, "#f23645"], [0.5, false, "#4caf50"], [0.618, true, "#089981"], [0.786, false, "#00bcd4"],
    [1, true, "#787b86"], [1.272, true, "#2962ff"], [1.618, true, "#f23645"], [2, true, "#9c27b0"], [2.618, true, "#e91e63"], [3.618, false, "#ff9800"],
  ];
  const DASH = { solid: [], dashed: [6, 4], dotted: [1.5, 3] };
  // Line tools that straighten to level when let go nearly level.
  const FLAT_TOOLS = ["trendLine", "trendRay", "arrow"];
  const TFS = ["5s", "10s", "15s", "30s", "1m", "2m", "3m", "4m", "5m", "6m", "10m", "12m", "15m", "20m", "30m", "1h", "4h", "1d"];

  const alpha = (hex, a) => (hex || "#787b86").slice(0, 7) + Math.round(Math.max(0, Math.min(1, a)) * 255).toString(16).padStart(2, "0");
  /** A curve through three points: the quadratic Bézier whose middle passes through b. */
  const curveCtrl = (a, b, c) => [2 * b[0] - (a[0] + c[0]) / 2, 2 * b[1] - (a[1] + c[1]) / 2];
  const isPos = (t) => t === "longPosition" || t === "shortPosition";
  const hasFill = (t) => ["rectangle", "ellipse", "headShoulders", "trianglePattern", "fibRetracement", "fibExtension", "longPosition", "shortPosition", "priceRange"].includes(t);

  class Drawings {
    /** host: { chart, series, bars(), sec(), interval(), digits(), symbol(), store, magnet(), onChange(), onEdit(d, isNew) } */
    constructor(host) {
      this.host = host;
      this.list = [];
      this.tool = null;
      this.pending = null; // the drawing being placed
      this.selected = null;
      this.gesture = null;
      // Toolbar switches: keep the tool after a drawing, lock all, hide all.
      this.keepTool = host.store.get("aurum.keepTool") === "1";
      this.lockAll = host.store.get("aurum.lockAll") === "1";
      this.hidden = false;
      this.undoStack = []; this.redoStack = []; this.baseline = "[]"; this.lastPush = 0;
      this.styles = {};
      try { this.styles = JSON.parse(host.store.get("aurum.drawStyles") || "{}"); } catch { /* none */ }
      const self = this;
      this.primitive = {
        attached(p) { self.requestUpdate = p.requestUpdate; },
        detached() {},
        updateAllViews() {},
        paneViews() {
          return [{
            zOrder: () => "top",
            // Painted on the device pixels (scaled back to CSS pixels) so lines snap to whole pixels: sharp.
            renderer: () => ({ draw: (target) => target.useBitmapCoordinateSpace(({ context, bitmapSize, horizontalPixelRatio: hr, verticalPixelRatio: vr }) => {
              self.dpr = hr || 1;
              context.save();
              context.scale(hr, vr);
              const paint = () => self.paint(context, bitmapSize.width / hr, bitmapSize.height / vr);
              if (window.AurumPop) window.AurumPop.wrap(context, paint); else paint();
              context.restore();
            }) }),
          }];
        },
      };
      host.series.attachPrimitive(this.primitive);
      // The condensed face comes from the web: drawn again once it is there.
      if (document.fonts && document.fonts.load) {
        Promise.all(["italic 700 12px \"Roboto Condensed\"", "italic 500 12px \"Roboto Condensed\"", "700 12px \"Roboto Condensed\""].map((f) => document.fonts.load(f).catch(() => null)))
          .then(() => this.update());
      }
    }

    static get tools() { return TOOLS; }
    static get categories() { return CATEGORIES; }
    static get colors() { return COLORS; }
    static get timeframes() { return TFS; }
    static isPosition(t) { return isPos(t); }
    static hasFill(t) { return hasFill(t); }

    update() { if (this.requestUpdate) this.requestUpdate(); }

    /* ----- storage ----- */

    key() { return "aurum.draw." + (this.host.symbol() || "XAUUSD"); }
    load() {
      try { this.list = JSON.parse(this.host.store.get(this.key()) || "[]").map((d) => this.upgrade(d)); } catch { this.list = []; }
      this.selected = null; this.pending = null;
      // Undo / redo start again with each symbol's drawings.
      this.undoStack = []; this.redoStack = []; this.baseline = JSON.stringify(this.list); this.lastPush = 0;
      this.update();
      this.host.onChange();
    }
    save() {
      const now = JSON.stringify(this.list);
      // History for undo: the state before each change (changes within half a second, as a drag or typing, are one).
      if (this.undoStack && !this.syncing && !this.restoring && now !== this.baseline) {
        if (Date.now() - this.lastPush > 500 || !this.undoStack.length) {
          this.undoStack.push(this.baseline);
          if (this.undoStack.length > 100) this.undoStack.shift();
        }
        this.lastPush = Date.now();
        this.redoStack = [];
      }
      this.baseline = now;
      try { this.host.store.set(this.key(), now); } catch { /* full */ }
      // Shared with the app through the VPS (not while a copy from there is being put in).
      if (this.host.onSave && !this.syncing) this.host.onSave(this);
      this.host.onChange();
    }

    canUndo() { return !!(this.undoStack && this.undoStack.length); }
    canRedo() { return !!(this.redoStack && this.redoStack.length); }
    /** Back to the drawings as they were before the last change (a drag, a delete, a new one, a setting). */
    undo() {
      if (!this.canUndo()) return false;
      this.redoStack.push(this.baseline);
      this.restore(this.undoStack.pop());
      return true;
    }
    redo() {
      if (!this.canRedo()) return false;
      this.undoStack.push(this.baseline);
      this.restore(this.redoStack.pop());
      return true;
    }
    restore(json) {
      try { this.list = JSON.parse(json).map((d) => this.upgrade(d)); } catch { return; }
      this.selected = null; this.pending = null; this.gesture = null;
      if (this.clearMulti) this.clearMulti();
      this.restoring = true;
      try { this.save(); } finally { this.restoring = false; }
      this.lastPush = 0;
      this.update();
    }

    /** Drawings from the VPS (made or changed in the app): they replace this chart's, saved here too. */
    replaceAll(list) {
      this.syncing = true;
      try {
        this.list = (list || []).filter((d) => d && d.tool && Array.isArray(d.pts)).map((d) => this.upgrade(d));
        if (this.selected && !this.list.some((d) => d.id === this.selected)) this.selected = null;
        this.save();
      } finally { this.syncing = false; }
      this.update();
    }

    /** Drawings saved by an earlier version get the options added since. */
    upgrade(d) {
      const base = this.defaults(d.tool);
      // Drawings from before the condensed bold italic look get it once (their bold / italic can be turned off again).
      if (d.fontV !== 2) { d.bold = true; d.italic = true; d.fontV = 2; }
      for (const k of Object.keys(base)) if (d[k] === undefined) d[k] = base[k];
      if (isPos(d.tool) && d.pts.length === 2) d.pts.push({ t: d.pts[1].t, p: this.target(d) });
      return d;
    }

    /* ----- coordinates: time ↔ logical index ↔ pixels ----- */

    timeToLogical(t) {
      const b = this.host.bars(), n = b.length, sec = this.host.sec();
      if (!n) return null;
      if (t <= b[0].time) return (t - b[0].time) / sec;
      if (t >= b[n - 1].time) return n - 1 + (t - b[n - 1].time) / sec;
      let lo = 0, hi = n - 1;
      while (hi - lo > 1) { const m = (lo + hi) >> 1; if (b[m].time <= t) lo = m; else hi = m; }
      return lo + (t - b[lo].time) / (b[hi].time - b[lo].time);
    }
    logicalToTime(l) {
      const b = this.host.bars(), n = b.length, sec = this.host.sec();
      if (!n) return null;
      if (l <= 0) return b[0].time + l * sec;
      if (l >= n - 1) return b[n - 1].time + (l - (n - 1)) * sec;
      const i = Math.floor(l);
      return b[i].time + (l - i) * (b[i + 1].time - b[i].time);
    }
    x(t) {
      const l = this.timeToLogical(t);
      if (l == null) return null;
      const ts = this.host.chart.timeScale();
      const i = Math.floor(l), a = ts.logicalToCoordinate(i), b = ts.logicalToCoordinate(i + 1);
      if (a == null || b == null) return null;
      return a + (b - a) * (l - i);
    }
    y(p) { return this.host.series.priceToCoordinate(p); }
    /** A chart point at (x, y). `snap`: "free" (or false) where the mouse is; "weak" (or undefined) on the
     *  candle under it, stuck to a candle's wick tip (its high or low, which is the body's edge when it has no
     *  wick) within 16 px, looking at that candle and the ones either side; "strong" (or true, the magnet)
     *  also its open / close, within 30 px. */
    point(x, y, snap, reachPx) {
      const mode = snap === true ? "strong" : snap === false ? "free" : snap || "weak";
      const ts = this.host.chart.timeScale();
      let l = ts.coordinateToLogical(x);
      if (l == null) return null;
      const a = ts.logicalToCoordinate(l), b = ts.logicalToCoordinate(l + 1);
      if (mode === "free" && a != null && b != null && b !== a) l = l + (x - a) / (b - a);
      else l = Math.round(l);
      let p = this.host.series.coordinateToPrice(y);
      if (p == null) return null;
      if (mode !== "free") {
        const bars = this.host.bars(), reach = reachPx || (mode === "strong" ? 30 : 16);
        let best = null;
        for (const k of [l, l - 1, l + 1]) {
          const bar = bars[k];
          if (!bar) continue;
          const levels = mode === "strong" ? [bar.high, bar.low, bar.open, bar.close] : [bar.high, bar.low];
          const bx = ts.logicalToCoordinate(k);
          for (const v of levels) {
            const vy = this.y(v);
            if (vy == null) continue;
            // Mostly by height; a neighbour counts a little farther than the candle under the mouse.
            const dist = Math.abs(vy - y) + (k === l ? 0 : Math.min(12, Math.abs((bx == null ? x : bx) - x) * 0.5));
            if (dist <= reach && (!best || dist < best.dist)) best = { dist, v, k };
          }
        }
        if (best) { p = best.v; l = best.k; }
      }
      return { t: this.logicalToTime(l), p: +p.toFixed(this.host.digits()) };
    }

    /** How points of the tool being drawn snap: free with Shift / Alt held and for the brush, else onto the
     *  candle (strongly with the magnet on). */
    snapMode(e) {
      if ((e && (e.shiftKey || e.altKey)) || this.tool === "brush" || (this.pending && this.pending.tool === "brush")) return "free";
      return this.host.magnet() ? "strong" : "weak";
    }

    /* ----- creating ----- */

    /** Layers of other charts that share the picked tool (two-chart layouts). */
    link(peers) { this.peers = peers.filter((p) => p !== this); }

    setTool(tool, fromPeer) {
      this.tool = tool;
      this.pending = null;
      this.selected = null;
      this.update();
      if (!fromPeer) (this.peers || []).forEach((p) => p.setTool(tool, true));
      this.host.onChange();
    }

    /** The look of a new drawing of `tool`: the user's saved default over the built-in one. */
    /** A tool's look for a new drawing: the app's own, under the look last given to that tool (`own` false:
     *  the app's own only). */
    defaults(tool, own = true) {
      const color = tool === "longPosition" ? COLORS[2] : tool === "shortPosition" ? COLORS[1] : tool === "text" ? "#ff9800" : COLORS[0];
      const base = {
        color, width: tool === "brush" ? 2 : 1, style: "solid", rr: 2, locked: false,
        // Line ends / box extension: "none" | "left" | "right" | "both".
        extend: "none",
        mid: false, midColor: "#787b86", midStyle: "dashed",
        fill: hasFill(tool), fillColor: color, fillOpacity: tool === "headShoulders" || tool === "trianglePattern" ? 10 : 15,
        text: "", textColor: tool === "text" ? "#ff9800" : color, fontSize: tool === "text" ? 18 : 12, bold: true, italic: true, fontV: 2,
        textBg: false, textBgColor: "#2a3449", textBorder: false, textBorderColor: "#787b86", wrap: false,
        // A box's text in its middle (on its 50 % line, which leaves room for it); other tools' over them.
        textV: tool === "rectangle" ? "middle" : "top", textH: "center",
        targetColor: "#089981", stopColor: "#f23645",
        hideOn: {},
      };
      if (tool === "fibRetracement" || tool === "fibExtension") {
        base.fib = {
          levels: (tool === "fibExtension" ? FIB_EXT_LEVELS : FIB_LEVELS).map(([v, on, c]) => ({ v, on, color: c })),
          oneColorOn: false, oneColor: "#2962ff", bg: true, bgOpacity: 10, reverse: false, prices: true, values: true,
          labelSide: tool === "fibExtension" ? "right" : "left", fontSize: 11, trend: true, extendLeft: false, extendRight: false,
        };
      }
      // Read again each time: another chart (the second symbol's, a pane, the bot's) may have set it since.
      const saved = own ? this.loadStyles()[tool] : null;
      const out = saved ? Object.assign(base, JSON.parse(JSON.stringify(saved))) : base;
      // A look remembered before the condensed bold italic text: that text style on top of it.
      if (out.fontV !== 2) { out.bold = true; out.italic = true; out.fontV = 2; }
      return out;
    }

    newDrawing(tool) {
      const d = Object.assign({ id: Math.random().toString(36).slice(2, 10), tool, pts: [] }, this.defaults(tool));
      // A template picked before drawing: its label on this drawing.
      if (this.nextText && this.nextText[tool]) { d.text = this.nextText[tool]; delete this.nextText[tool]; }
      return d;
    }

    /** The look just given to a drawing becomes its tool's look for the next ones (like TradingView),
     * with no need to save it by hand. Position tools keep their own R:R per drawing. */
    remember(d) {
      if (!d || !d.tool) return;
      this.saveAsDefault(d);
      (this.peers || []).forEach((p) => { p.styles = this.styles; });
    }

    /** Remembers the look of `d` as the default for its tool (the "Bản mẫu" menu). */
    saveAsDefault(d) {
      const keep = JSON.parse(JSON.stringify(d));
      ["id", "tool", "pts", "text", "locked", "_box"].forEach((k) => delete keep[k]);
      // Over what is saved now (not this chart's copy from when it opened: another chart's looks are kept).
      this.loadStyles();
      this.styles[d.tool] = keep;
      try { this.host.store.set("aurum.drawStyles", JSON.stringify(this.styles)); } catch { /* full */ }
    }
    /* Named templates ("Lưu bản mẫu vẽ dưới dạng…"), like TradingView. Lines of every kind share theirs: one
     * saved on a trend line serves a ray or a level too. */
    tplKeys(tool) { return LINE_TOOLS.includes(tool) ? ["@lines"].concat(LINE_TOOLS) : [tool]; }
    allTemplates() { try { return JSON.parse(this.host.store.get("aurum.drawTpl") || "{}") || {}; } catch { return {}; } }
    templates(tool) {
      const all = this.allTemplates(), out = {};
      // The shared ones first; those kept per tool by earlier versions after them.
      this.tplKeys(tool).forEach((k) => Object.entries(all[k] || {}).forEach(([n, st]) => { if (!(n in out)) out[n] = st; }));
      return out;
    }
    saveTemplate(d, name) {
      const all = this.allTemplates(), keys = this.tplKeys(d.tool);
      const keep = JSON.parse(JSON.stringify(d));
      ["id", "tool", "pts", "locked", "_box"].forEach((k) => delete keep[k]);
      if (!keep.text) delete keep.text; // a label written on the drawing comes back with the template
      keys.forEach((k) => { if (all[k]) delete all[k][name]; });
      (all[keys[0]] = all[keys[0]] || {})[name] = keep;
      try { this.host.store.set("aurum.drawTpl", JSON.stringify(all)); } catch { /* full */ }
    }
    deleteTemplate(tool, name) {
      const all = this.allTemplates();
      this.tplKeys(tool).forEach((k) => { if (all[k]) delete all[k][name]; });
      try { this.host.store.set("aurum.drawTpl", JSON.stringify(all)); } catch { /* full */ }
    }
    /** Picked while the tool is chosen (before drawing): the next drawing starts with that look. */
    useTemplate(tool, name) {
      if (!name) { this.resetDefault(tool); if (this.nextText) delete this.nextText[tool]; } else {
        const style = this.templates(tool)[name];
        if (!style) return;
        const look = Object.assign(this.defaults(tool), JSON.parse(JSON.stringify(style)));
        ["id", "tool", "pts", "text", "locked", "_box"].forEach((k) => delete look[k]);
        // The template's label goes on the next drawing only (the look stays for the ones after it).
        this.nextText = this.nextText || {};
        if (style.text) this.nextText[tool] = style.text; else delete this.nextText[tool];
        this.loadStyles();
        this.styles[tool] = look;
        try { this.host.store.set("aurum.drawStyles", JSON.stringify(this.styles)); } catch { /* full */ }
      }
      (this.peers || []).forEach((p) => { p.styles = this.styles; });
    }
    /** The template the next drawing of `tool` starts with, if its look is one of them. */
    nextTemplate(tool) {
      const cur = this.defaults(tool);
      return Object.entries(this.templates(tool)).find(([, st]) => ["color", "width", "style"].every((k) => st[k] === undefined || JSON.stringify(st[k]) === JSON.stringify(cur[k])))?.[0] || null;
    }
    /** Applies a named template (or, `name` null, the app's own look for the tool) to `d`; that look is then
     *  the tool's look for the next drawings too, as any look given by hand is. */
    applyTemplate(d, name) {
      const style = name ? this.templates(d.tool)[name] : this.defaults(d.tool, false);
      if (!style) return;
      // The template's label too, when it has one (else the drawing keeps its own).
      const keep = { id: d.id, tool: d.tool, pts: d.pts, text: name && style.text ? style.text : d.text, locked: d.locked };
      Object.keys(d).forEach((k) => delete d[k]);
      Object.assign(d, this.defaults(d.tool, false), JSON.parse(JSON.stringify(style)), keep);
      this.changed(d);
      this.remember(d);
    }

    /** Every tool's last look, as saved (one store for all the charts). */
    loadStyles() {
      try { this.styles = JSON.parse(this.host.store.get("aurum.drawStyles") || "{}") || {}; } catch { this.styles = {}; }
      return this.styles;
    }

    resetDefault(tool) {
      this.loadStyles();
      delete this.styles[tool];
      try { this.host.store.set("aurum.drawStyles", JSON.stringify(this.styles)); } catch { /* full */ }
    }

    finish() {
      const d = this.pending;
      this.pending = null;
      this.tool = d && this.keepTool ? d.tool : null;
      if (!d) return;
      // Drawn with two taps as well as with a drag.
      this.flatten(d, d.pts.length - 1, this.raw);
      this.raw = null;
      if (isPos(d.tool)) { if (d.pts.length < 3) d.pts.push({ t: d.pts[1].t, p: this.target(d) }); this.fixPosition(d, 1); }
      this.list.push(d);
      (this.peers || []).forEach((p) => { if (!p.pending) { p.tool = this.tool; p.update(); } });
      this.selected = this.tool ? null : d.id;
      this.hidden = false;
      this.save();
      this.update();
      // A new text opens its editor straight away, like TradingView.
      if (d.tool === "text" && this.host.onEdit) { this.selected = d.id; this.host.onEdit(d, true); }
    }

    /**
     * Long: stop below and target above the entry; short the other way. A handle
     * cannot drag a position inside out. The stop and target share their right edge.
     */
    fixPosition(d, moved) {
      const [e, s, t] = d.pts;
      // The closest a stop or target may come to the entry (one hundredth of a percent, at least a tick).
      const tick = Math.max(Math.pow(10, -this.host.digits()), Math.abs(e.p) * 0.0001);
      const long = d.tool === "longPosition";
      if (moved === 0 && t) {
        // The entry stays between the stop and the target.
        e.p = long ? Math.min(Math.max(e.p, s.p + tick), t.p - tick) : Math.max(Math.min(e.p, s.p - tick), t.p + tick);
      }
      s.p = long ? Math.min(s.p, e.p - tick) : Math.max(s.p, e.p + tick);
      if (t) {
        t.p = long ? Math.max(t.p, e.p + tick) : Math.min(t.p, e.p - tick);
        if (moved === 2) s.t = t.t; else t.t = s.t;
        d.rr = Math.round(Math.abs(t.p - e.p) / Math.abs(e.p - s.p) * 100) / 100;
      }
      [e, s, t].forEach((p) => { if (p) p.p = +p.p.toFixed(this.host.digits()); });
    }

    /* ----- pointer: returns true when the drawing layer takes the gesture ----- */

    down(x, y, e) {
      const touch = e.pointerType !== "mouse";
      this.lastEvent = e;
      this.clearMulti();
      // "Thêm chữ" on the picked line / rectangle: a TAP there types its text right on the chart — only once the
      // press is let go without moving (see up), so pressing there still drags the drawing or its ends (a short
      // line's ends sit right by it).
      const at = this.addAt;
      this.addTap = !this.tool && at && at.id === this.selected && Math.hypot(x - at.x, y - at.y) <= at.r ? at : null;
      if (this.tool) {
        const spec = TOOLS[this.tool];
        const pt = this.point(x, y, this.snapMode(e));
        if (!pt) return true;
        if (!this.pending && isPos(this.tool)) {
          // A position is placed with one tap, sized to the chart on screen (like TradingView); its stop,
          // target and width are then dragged one at a time.
          this.pending = this.newDrawing(this.tool);
          this.pending.pts = this.positionAt(this.pending, pt);
          this.finish();
          return true;
        }
        if (!this.pending) {
          this.pending = this.newDrawing(this.tool);
          this.pending.pts = [pt];
          if (spec.n === 1) { this.finish(); return true; }
          this.pending.pts.push(Object.assign({}, pt));
          this.gesture = { kind: "create", x, y, moved: false };
          this.raw = [[x, y], [x, y]];
        } else {
          // Next click of a multi-point tool.
          const pts = this.pending.pts;
          pts[pts.length - 1] = pt;
          if (this.raw) this.raw[1] = [x, y];
          const last = pts[pts.length - 2];
          const closing = this.tool === "path" && last && Math.hypot(this.x(last.t) - x, this.y(last.p) - y) < 10;
          if (closing || pts.length >= spec.n) { if (closing) pts.pop(); this.finish(); return true; }
          pts.push(Object.assign({}, pt));
          this.gesture = { kind: "create", x, y, moved: false };
        }
        this.update();
        return true;
      }
      const tol = touch ? 14 : 8;
      const hit = this.hitTest(x, y, tol);
      const under = hit ? this.hitAll(x, y, tol).map((h) => h.d.id) : [];
      const wasPicked = hit && hit.d.id === this.selected && hit.handle == null;
      if (!hit) {
        if (this.selected) { this.selected = null; this.update(); this.host.onChange(); return "deselect"; }
        return false;
      }
      this.selected = hit.d.id;
      (this.peers || []).forEach((p) => { if (p.selected) { p.selected = null; p.update(); } });
      if (!hit.d.locked && !this.lockAll && hit.handle === "rot" && FLAT_TOOLS.includes(hit.d.tool) && !hit.d.rot && hit.d.pts.length === 2) {
        // A trend line's knob: the line itself turns round its middle (its two points move, it stays a plain line,
        // slanted as wanted), and once let go each end is pulled onto the nearest candle's high / low — never
        // straightened to level.
        const pts = hit.d.pts.map((p) => [this.x(p.t), this.y(p.p)]);
        const c = [(pts[0][0] + pts[1][0]) / 2, (pts[0][1] + pts[1][1]) / 2];
        this.gesture = { kind: "rotline", d: hit.d, x, y, c, p0: pts, a0: Math.atan2(y - c[1], x - c[0]), moved: false };
      } else if (!hit.d.locked && !this.lockAll && hit.handle === "rot") {
        // The rotate knob: the drawing turns around its centre (kept as a time / price point while it turns).
        const pts = hit.d.pts.map((p) => [this.x(p.t), this.y(p.p)]);
        const c = this.pivot(hit.d, pts) || this.centre(pts);
        if (!hit.d.rotC || !hit.d.rot) { const cp = this.point(c[0], c[1], false); if (cp) hit.d.rotC = cp; }
        this.gesture = { kind: "rotate", d: hit.d, x, y, c, a0: Math.atan2(y - c[1], x - c[0]), rot0: hit.d.rot || 0, moved: false };
      } else if (!hit.d.locked && !this.lockAll) {
        this.gesture = { kind: hit.handle != null ? "handle" : "move", d: hit.d, handle: hit.handle, x, y,
          start: hit.d.pts.map((p) => Object.assign({}, p)), anchor: this.point(x, y, false), moved: false,
          under: wasPicked ? under : null };
      } else if (wasPicked && under.length > 1) {
        this.gesture = { kind: "pick", d: hit.d, x, y, moved: false, under };
      }
      this.update();
      this.host.onChange();
      return true;
    }

    move(x, y, e) {
      if (e) this.lastEvent = e;
      const g = this.gesture;
      if (!g) {
        if (this.pending && this.pending.pts.length) {
          const pt = this.point(x, y, this.snapMode(this.lastEvent));
          if (pt) { this.pending.pts[this.pending.pts.length - 1] = pt; this.constrain(this.pending, this.pending.pts.length - 1); this.update(); }
          if (this.raw) this.raw[1] = [x, y];
        }
        return false;
      }
      g.lastX = x; g.lastY = y;
      if (Math.hypot(x - g.x, y - g.y) > 4) g.moved = true;
      if (g.kind === "create") {
        if (this.raw) this.raw[1] = [x, y];
        const pt = this.point(x, y, this.snapMode(this.lastEvent));
        if (!pt) return true;
        const d = this.pending;
        if (d.tool === "brush") { if (g.moved) d.pts.push(pt); } else { d.pts[d.pts.length - 1] = pt; this.constrain(d, d.pts.length - 1); }
      } else if (g.kind === "rotline") {
        const da = Math.atan2(y - g.c[1], x - g.c[0]) - g.a0, cos = Math.cos(da), sin = Math.sin(da);
        g.p0.forEach(([px, py], i) => {
          const dx = px - g.c[0], dy = py - g.c[1];
          const pt = this.point(g.c[0] + dx * cos - dy * sin, g.c[1] + dx * sin + dy * cos, false);
          if (pt) g.d.pts[i] = pt;
        });
      } else if (g.kind === "rotate") {
        let deg = g.rot0 + (Math.atan2(y - g.c[1], x - g.c[0]) - g.a0) * 180 / Math.PI;
        if (this.lastEvent && this.lastEvent.shiftKey) deg = Math.round(deg / 15) * 15;
        deg = ((deg % 360) + 360) % 360;
        g.d.rot = Math.abs(deg) < 0.5 || Math.abs(deg - 360) < 0.5 ? 0 : +deg.toFixed(1);
      } else if (g.kind === "handle") {
        // A turned drawing's handle: the finger read in its own unturned frame.
        if (g.d.rot) { const pts0 = g.d.pts.map((p) => [this.x(p.t), this.y(p.p)]); [x, y] = this.local(g.d, pts0, x, y); }
        const pt = this.point(x, y, g.d.tool === "brush" ? "free" : this.snapMode(this.lastEvent));
        const d = g.d;
        if (pt && isPos(d.tool) && d.pts.length >= 3 && g.handle > 0) {
          // Stop and target handles move only their own price; the one on the entry line only the width.
          if (g.handle === 3) {
            const t = Math.max(pt.t, this.logicalToTime(this.timeToLogical(d.pts[0].t) + 2));
            d.pts[1].t = t; d.pts[2].t = t;
          } else d.pts[g.handle].p = pt.p;
          this.constrain(d, g.handle === 3 ? 1 : g.handle);
        } else if (pt && d.tool === "rectangle" && g.handle >= 2) {
          // The other corners and the sides' middles: each moves only the edge(s) it sits on.
          const [a, b] = d.pts, hnd = g.handle;
          if (hnd === 2) { b.t = pt.t; a.p = pt.p; } else if (hnd === 3) { a.t = pt.t; b.p = pt.p; }
          else if (hnd === 4) a.p = pt.p; else if (hnd === 5) b.p = pt.p;
          else if (hnd === 6) a.t = pt.t; else if (hnd === 7) b.t = pt.t;
        } else if (pt) { d.pts[g.handle] = pt; this.constrain(d, g.handle); }
      } else if (g.kind === "move" && g.anchor) {
        const now = this.point(x, y, false);
        if (!now) return true;
        const dl = this.timeToLogical(now.t) - this.timeToLogical(g.anchor.t), dp = now.p - g.anchor.p;
        g.d.pts = g.start.map((p) => ({ t: this.logicalToTime(this.timeToLogical(p.t) + dl), p: +(p.p + dp).toFixed(this.host.digits()) }));
        // A turned drawing's pivot goes with it.
        if (g.d.rotC) {
          if (!g.rotStart) g.rotStart = Object.assign({}, g.d.rotC);
          g.d.rotC = { t: this.logicalToTime(this.timeToLogical(g.rotStart.t) + dl), p: g.rotStart.p + dp };
        }
      }
      this.update();
      return true;
    }

    constrain(d, index) {
      if (isPos(d.tool) && d.pts.length >= 2) this.fixPosition(d, index);
      if ((d.tool === "horizontalLine" || d.tool === "horizontalRay") && d.pts.length) d.pts[0].p = +d.pts[0].p.toFixed(this.host.digits());
    }

    /** A trend line let go almost level (6° or less on screen, so a sideways drag that wandered a little)
     * becomes exactly level: measuring between two candles. A line drawn along a trend, steeper than that,
     * is left as drawn. `moved` is the point dragged (the other end keeps its price). */
    flatten(d, moved, raw) {
      // "Tự nằm ngang" off in the drawing's settings: always as drawn.
      if (!d || !FLAT_TOOLS.includes(d.tool) || d.pts.length < 2 || d.autoLevel === false) return;
      const [a, b] = d.pts, xa = this.x(a.t), xb = this.x(b.t), ya = this.y(a.p), yb = this.y(b.p);
      if ([xa, xb, ya, yb].some((v) => v == null)) return;
      if (ya === yb) return;
      // Judged by where the finger went (`raw`: the fixed end and the finger), not the points the magnet
      // pulled onto candle highs and lows, which tilt a sideways drag.
      const [p0, p1] = raw || [[xa, ya], [xb, yb]];
      const dx = Math.abs(p1[0] - p0[0]), dy = Math.max(Math.abs(p1[1] - p0[1]), 0.0001);
      if (dy > 0 && dx >= 20 && dy <= dx * Math.tan(6 * Math.PI / 180)) {
        if (moved === 0) a.p = b.p; else b.p = a.p;
      }
    }

    up() {
      const g = this.gesture, tap = this.addTap;
      this.gesture = null;
      this.addTap = null;
      if (tap && (!g || (!g.moved && g.kind !== "create"))) {
        const d = this.list.find((x2) => x2.id === tap.id);
        if (d && !d.locked && !this.lockAll) { this.inlineText(d, tap); this.update(); return true; }
      }
      if (!g) return false;
      if (g.kind === "rotline" && g.moved) {
        // Each end onto the nearest candle's wick tip (its high or low) within 26 px, on that candle.
        g.d.pts = g.d.pts.map((p) => {
          const px = this.x(p.t), py = this.y(p.p);
          return px == null || py == null ? p : this.point(px, py, "weak", 26) || p;
        });
      }
      if (g.kind === "handle" && g.moved && g.d.pts.length === 2 && g.lastX != null && !g.d.rot) {
        // The other end stays put; the finger is where this one went.
        const o = g.d.pts[1 - g.handle];
        this.flatten(g.d, g.handle, [[this.x(o.t), this.y(o.p)], [g.lastX, g.lastY]]);
      }
      if (g.kind === "create") {
        const spec = TOOLS[this.pending.tool];
        // Dragged out a two-point tool (or a brush stroke): done. A tap waits for the next tap.
        if (spec.n === -1 || (g.moved && spec.n === 2)) this.finish();
        else if (g.moved && this.pending.pts.length >= spec.n) this.finish();
        else if (g.moved) { this.pending.pts.push(Object.assign({}, this.pending.pts[this.pending.pts.length - 1])); }
      } else if (g.moved) {
        if (g.kind !== "pick") this.save();
      } else if (g.under && g.under.length > 1) {
        // A tap (no drag) on the drawing already picked, with others under it: the next one down is picked.
        const i = g.under.indexOf(g.d.id);
        this.selected = g.under[(i + 1) % g.under.length];
        this.host.onChange();
      }
      this.update();
      return true;
    }

    cancel(fromPeer) {
      this.pending = null; this.tool = null; this.gesture = null;
      this.update();
      if (!fromPeer) (this.peers || []).forEach((p) => p.cancel(true));
      this.host.onChange();
    }

    get current() { return this.list.find((d) => d.id === this.selected) || null; }

    /* ----- several drawings at once (Ctrl + drag a box) ----- */

    /** The drawings with a point inside the box (x0, y0)–(x1, y1) on screen, shown picked; their count. */
    selectIn(x0, y0, x1, y1) {
      const [l, r] = [Math.min(x0, x1), Math.max(x0, x1)], [t, b] = [Math.min(y0, y1), Math.max(y0, y1)];
      this.multi = new Set();
      if (!this.hidden) {
        this.list.forEach((d) => {
          if (!this.shownNow(d)) return;
          const inside = d.pts.some((p) => { const x = this.x(p.t), y = this.y(p.p); return x != null && y != null && x >= l && x <= r && y >= t && y <= b; });
          if (inside) this.multi.add(d.id);
        });
      }
      this.selected = null;
      this.update();
      this.host.onChange();
      return this.multi.size;
    }
    get multiCount() { return this.multi ? this.multi.size : 0; }
    clearMulti() { if (this.multiCount) { this.multi = null; this.update(); } }
    /** Deletes every drawing picked by the box (locked ones too: the box is an explicit choice). */
    removeMulti() {
      if (!this.multiCount) return 0;
      const n = this.multi.size, ids = this.multi;
      this.list = this.list.filter((d) => !ids.has(d.id));
      this.multi = null;
      this.save(); this.update();
      return n;
    }

    /** The drawing under the mouse (labels of positions light up). */
    hover(id) {
      if (id === this.hoverId) return;
      this.hoverId = id;
      this.update();
    }

    remove(id) {
      this.list = this.list.filter((d) => d.id !== id);
      if (this.selected === id) this.selected = null;
      this.save(); this.update();
    }
    clear() { this.list = []; this.selected = null; this.save(); this.update(); }

    /** Changes the selected drawing (from the floating bar or the settings panel). */
    restyle(changes) {
      const d = this.current;
      if (!d) return;
      Object.assign(d, changes);
      if (changes.color && hasFill(d.tool) && !changes.fillColor) d.fillColor = changes.color;
      this.changed(d);
      this.remember(d);
    }
    changed(d) {
      if (isPos(d.tool) && d.pts.length >= 3) this.fixPosition(d, 1);
      this.save(); this.update();
    }

    /* ----- rotation: any drawing turned by d.rot degrees around d.rotC (a time / price point, its centre when the
     * turn started); painting rotates the canvas, hits and drags work in the drawing's own unturned frame ----- */

    /** The drawing's centre on screen: the middle of its points' box (its point for a one-point tool). */
    centre(pts) {
      if (pts.length === 1) return [pts[0][0], pts[0][1]];
      const xs = pts.map((p) => p[0]), ys = pts.map((p) => p[1]);
      return [(Math.min(...xs) + Math.max(...xs)) / 2, (Math.min(...ys) + Math.max(...ys)) / 2];
    }
    /** The pivot of a turned drawing on screen (null when it is not turned). */
    pivot(d, pts) {
      if (!d.rot) return null;
      if (d.rotC) { const x = this.x(d.rotC.t), y = this.y(d.rotC.p); if (x != null && y != null) return [x, y]; }
      return this.centre(pts);
    }
    /** (x, y) on screen into the drawing's own unturned frame. */
    local(d, pts, x, y) {
      const c = this.pivot(d, pts);
      if (!c) return [x, y];
      const r = -d.rot * Math.PI / 180, dx = x - c[0], dy = y - c[1];
      return [c[0] + dx * Math.cos(r) - dy * Math.sin(r), c[1] + dx * Math.sin(r) + dy * Math.cos(r)];
    }
    /** Where the rotate knob sits, in the drawing's own frame: over the middle of its top edge. */
    knob(d, pts) {
      const c = d.rot ? this.pivot(d, pts) : this.centre(pts);
      const top = Math.min(...pts.map((p) => p[1]), d._box ? d._box.y : Infinity);
      return [c[0], Math.min(top, c[1]) - 30];
    }

    shownNow(d) {
      const tf = this.host.interval ? this.host.interval() : null;
      return !(tf && d.hideOn && d.hideOn[tf]);
    }

    /* ----- hit testing ----- */

    /** Every drawing under (x, y), topmost first: `area` when only its filled inside is hit, not a line. */
    hitAll(x, y, tol) {
      if (this.hidden) return [];
      const out = [];
      for (let k = this.list.length - 1; k >= 0; k--) {
        const d = this.list[k];
        if (!this.shownNow(d)) continue;
        const pts = d.pts.map((p) => [this.x(p.t), this.y(p.p)]);
        if (pts.some(([a, b]) => a == null || b == null)) continue;
        const [lx, ly] = this.local(d, pts, x, y);
        if (d.id === this.selected) {
          const k = this.knob(d, pts);
          if (Math.hypot(k[0] - lx, k[1] - ly) <= tol + 2) { out.push({ d, handle: "rot", area: false }); continue; }
          const h = this.handles(d, pts).findIndex(([a, b]) => Math.hypot(a - lx, b - ly) <= tol);
          if (h >= 0) { out.push({ d, handle: h, area: false }); continue; }
        }
        const hit = this.near(d, pts, lx, ly, tol);
        if (hit) out.push({ d, handle: null, area: hit === "area" });
      }
      return out;
    }

    /** The drawing a press at (x, y) takes when drawings overlap: the picked one's handle, then the picked one
     *  itself (so it moves even under another), then a line or outline, then a filled inside — topmost first. */
    hitTest(x, y, tol) {
      const hits = this.hitAll(x, y, tol);
      return hits.find((h) => h.handle != null) || hits.find((h) => h.d.id === this.selected)
        || hits.find((h) => !h.area) || hits[0] || null;
    }

    handles(d, pts) {
      if (d.tool === "brush") return [];
      if (isPos(d.tool) && pts.length >= 3) return [pts[0], pts[1], [pts[1][0], pts[2][1]], [pts[1][0], pts[0][1]]];
      if (d.tool === "rectangle" && pts.length >= 2) {
        // As Topstep / TradingView: the 4 corners (0, 1 the drawn points, 2, 3 the other two) and the middle of
        // each side (4 top / 5 bottom move one price, 6 left / 7 right one time), so one side is dragged alone.
        const [a, b] = pts, mx = (a[0] + b[0]) / 2, my = (a[1] + b[1]) / 2;
        return [a, b, [b[0], a[1]], [a[0], b[1]], [mx, a[1]], [mx, b[1]], [a[0], my], [b[0], my]];
      }
      return pts;
    }

    near(d, pts, x, y, tol) {
      const seg = (a, b) => {
        const dx = b[0] - a[0], dy = b[1] - a[1], len = dx * dx + dy * dy;
        const t = len ? Math.max(0, Math.min(1, ((x - a[0]) * dx + (y - a[1]) * dy) / len)) : 0;
        return Math.hypot(a[0] + t * dx - x, a[1] + t * dy - y) <= tol;
      };
      const inBox = (a, b) => x >= Math.min(a[0], b[0]) - tol && x <= Math.max(a[0], b[0]) + tol && y >= Math.min(a[1], b[1]) - tol && y <= Math.max(a[1], b[1]) + tol;
      const [p0, p1] = pts;
      switch (d.tool) {
        case "horizontalLine": return Math.abs(y - p0[1]) <= tol;
        case "horizontalRay": return Math.abs(y - p0[1]) <= tol && x >= p0[0] - tol;
        case "verticalLine": return Math.abs(x - p0[0]) <= tol;
        case "text": { const b = d._box; return b ? x >= b.x - 4 && x <= b.x + b.w + 4 && y >= b.y - 4 && y <= b.y + b.h + 4 : Math.hypot(x - p0[0], y - p0[1]) < 14; }
        case "anchoredVolume": return Math.abs(x - p0[0]) <= tol || (x >= p0[0] && Math.abs(y - p0[1]) < 40);
        case "trendRay": return seg(p0, [p0[0] + (p1[0] - p0[0]) * 1000, p0[1] + (p1[1] - p0[1]) * 1000]);
        case "rectangle": case "ellipse": {
          // The outline only (inside too when filled), so the chart can still be dragged from an empty box.
          const box = [[p0[0], p0[1]], [p1[0], p0[1]], [p1[0], p1[1]], [p0[0], p1[1]], [p0[0], p0[1]]];
          for (let i = 1; i < box.length; i++) if (seg(box[i - 1], box[i])) return true;
          return d.fill && d.tool === "rectangle" && inBox(p0, p1) ? "area" : false;
        }
        case "priceRange": case "fixedRangeVolume": case "fibRetracement": return inBox(p0, p1) ? "area" : false;
        case "curve": {
          if (pts.length < 3) return seg(p0, p1);
          const k = curveCtrl(pts[0], pts[1], pts[2]);
          let prev = pts[0];
          for (let i = 1; i <= 32; i++) {
            const t = i / 32, u = 1 - t;
            const q = [u * u * pts[0][0] + 2 * u * t * k[0] + t * t * pts[2][0], u * u * pts[0][1] + 2 * u * t * k[1] + t * t * pts[2][1]];
            if (seg(prev, q)) return true;
            prev = q;
          }
          return false;
        }
        case "longPosition": case "shortPosition": {
          const right = Math.max(p0[0], p1[0], p0[0] + 40);
          const yT = pts[2] ? pts[2][1] : this.y(this.target(d));
          return inBox(p0, [right, p1[1]]) || inBox(p0, [right, yT]) ? "area" : false;
        }
        default:
          for (let i = 1; i < pts.length; i++) if (seg(pts[i - 1], pts[i])) return true;
          return pts.length === 1 && Math.hypot(p0[0] - x, p0[1] - y) <= tol;
      }
    }

    /** A new position at `pt` that fits the chart on screen: the stop an eighth of the visible price range
     *  away, the target at the tool's R:R (kept on screen), the box a fifth of the visible bars wide. */
    positionAt(d, pt) {
      const bars = this.host.bars(), ts = this.host.chart.timeScale(), vr = ts.getVisibleLogicalRange();
      const l0 = this.timeToLogical(pt.t);
      let hi = -Infinity, lo = Infinity;
      if (vr && bars.length) {
        for (let i = Math.max(0, Math.floor(vr.from)); i <= Math.min(bars.length - 1, Math.ceil(vr.to)); i++) { hi = Math.max(hi, bars[i].high); lo = Math.min(lo, bars[i].low); }
      }
      const range = isFinite(hi) && hi > lo ? hi - lo : Math.abs(pt.p) * 0.004;
      const long = d.tool === "longPosition", dir = long ? 1 : -1;
      const risk = range / 8, rr = d.rr > 0 ? d.rr : 2;
      // The target stays on screen: at most 3/8 of the range away.
      const reward = Math.min(risk * rr, range * 0.375);
      const bars5 = vr ? Math.max(8, Math.round((vr.to - vr.from) / 5)) : 20;
      const right = this.logicalToTime(l0 + bars5);
      const dg = this.host.digits();
      return [{ t: pt.t, p: pt.p }, { t: right, p: +(pt.p - dir * risk).toFixed(dg) }, { t: right, p: +(pt.p + dir * reward).toFixed(dg) }];
    }

    target(d) {
      if (d.pts[2]) return d.pts[2].p;
      const [a, b] = d.pts;
      return a.p + (a.p - b.p) * (d.rr || 2);
    }

    /* ----- painting ----- */

    /** Where a picked line / rectangle takes its text (the middle of the line, the middle of the box), with a faint
     *  "Thêm chữ" there while it has none (as TradingView's "Add text"); remembered for a tap (see down). */
    paintAddText(g, d, pts, w) {
      this.addAt = null;
      const TEXTABLE = { trendLine: 1, arrow: 1, trendRay: 1, horizontalLine: 1, horizontalRay: 1, rectangle: 1 };
      if (!TEXTABLE[d.tool] || !pts.length) return;
      const [p0, p1] = pts;
      let m, ang = 0;
      if (d.tool === "horizontalLine") m = [w / 2, p0[1]];
      else if (d.tool === "horizontalRay") m = [(p0[0] + w) / 2, p0[1]];
      else if (d.tool === "rectangle") m = [(p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2];
      else {
        const [L, R] = p0[0] <= p1[0] ? [p0, p1] : [p1, p0];
        m = [(L[0] + R[0]) / 2, (L[1] + R[1]) / 2];
        ang = Math.atan2(R[1] - L[1], R[0] - L[0]);
      }
      // Too small a line / box to hold it beside its ends (they are dragged there): no "Thêm chữ" (settings → Văn bản).
      if (pts.length > 1 && d.tool !== "horizontalLine" && d.tool !== "horizontalRay" && Math.hypot(p1[0] - p0[0], p1[1] - p0[1]) < 110) return;
      g.save();
      g.font = this.font(d);
      const label = "Thêm chữ", tw = g.measureText(d.text || label).width;
      this.addAt = { id: d.id, x: m[0], y: m[1], r: Math.max(18, tw / 2 + 8), ang };
      if (!d.text) {
        g.translate(m[0], m[1]); g.rotate(ang);
        g.textAlign = "center"; g.textBaseline = "middle";
        const light = document.documentElement.dataset.theme === "light";
        g.lineWidth = 4; g.strokeStyle = light ? "rgba(255,255,255,0.9)" : "rgba(11,15,23,0.9)"; g.lineJoin = "round";
        g.strokeText(label, 0, 0);
        g.fillStyle = "#e0596a";
        g.fillText(label, 0, 0);
      }
      g.restore();
    }

    /** The text typed right on the chart over the picked drawing: Enter or tapping away keeps it, Esc leaves it. */
    inlineText(d, at) {
      const el = this.host.chart && this.host.chart.chartElement ? this.host.chart.chartElement() : null;
      if (!el) { if (this.host.onEdit) this.host.onEdit(d, false); return; }
      const r = el.getBoundingClientRect(), inp = document.createElement("input");
      inp.value = d.text || ""; inp.placeholder = "Nhập chữ…";
      inp.setAttribute("enterkeyhint", "done");
      Object.assign(inp.style, { position: "fixed", left: r.left + at.x + "px", top: r.top + at.y + "px", transform: `translate(-50%, -50%) rotate(${at.ang || 0}rad)`,
        zIndex: 9999, font: this.font(d), color: d.textColor || d.color || "#2962ff", background: "rgba(255,255,255,0.97)", border: "1px solid #2962ff",
        borderRadius: "6px", padding: "3px 8px", minWidth: "140px", textAlign: "center", outline: "none", boxShadow: "0 4px 14px rgba(0,0,0,.25)" });
      document.body.appendChild(inp);
      setTimeout(() => { inp.focus(); inp.select(); }, 0);
      const done = (keep) => {
        if (!inp.isConnected) return;
        if (keep && inp.value.trim() !== (d.text || "")) { d.text = inp.value.trim(); this.save(); this.host.onChange(); }
        inp.remove();
        this.update();
      };
      inp.addEventListener("keydown", (ev) => { ev.stopPropagation(); if (ev.key === "Enter") done(true); else if (ev.key === "Escape") done(false); });
      inp.addEventListener("blur", () => done(true));
    }

    paint(g, w, h) {
      const shown = this.hidden ? [] : this.list.filter((d) => this.shownNow(d));
      const all = this.pending ? shown.concat([this.pending]) : shown;
      if (!all.length) return;
      const focus = !!this.selected && shown.some((x) => x.id === this.selected);
      g.save();
      all.forEach((d) => {
        const pts = d.pts.map((p) => [this.x(p.t), this.y(p.p)]);
        if (pts.some(([a, b]) => a == null || b == null)) return;
        g.save();
        // A turned drawing: the canvas turned around its pivot, everything drawn as if it were not.
        const c = this.pivot(d, pts);
        if (c) { g.translate(c[0], c[1]); g.rotate(d.rot * Math.PI / 180); g.translate(-c[0], -c[1]); }
        g.save();
        // The picked drawing stands out: a soft glow in its colour, the others faded behind it.
        const picked = d.id === this.selected && d !== this.pending;
        if (picked) {
          // A wide glow drawn first (faint), then the drawing itself with a tighter one on top.
          g.save(); g.globalAlpha = 0.55; g.shadowColor = alpha(d.color, 1); g.shadowBlur = 22;
          try { this.paintOne(g, d, pts, w, h); } catch { /* none */ }
          g.restore();
          g.shadowColor = alpha(d.color, 0.95); g.shadowBlur = 8;
        } else if (focus && d !== this.pending && !(this.multi && this.multi.has(d.id))) g.globalAlpha = 0.4;
        try { this.paintOne(g, d, pts, w, h); } catch { /* skip a broken drawing */ }
        g.restore();
        if (d.id === this.selected && d !== this.pending && !d.rot) { try { this.paintAddText(g, d, pts, w); } catch { /* none */ } }
        if (d.id === this.selected && d !== this.pending && !d.locked && !this.lockAll) {
          // The rotate knob over the drawing, joined to it by a thin stem; its angle under it once turned.
          const k = this.knob(d, pts), light = document.documentElement.dataset.theme === "light";
          g.setLineDash([2, 3]); g.strokeStyle = alpha(d.color, 0.7); g.lineWidth = 1;
          g.beginPath(); g.moveTo(k[0], k[1] + 9); g.lineTo(k[0], k[1] + 24); g.stroke();
          g.setLineDash([]);
          g.fillStyle = light ? "#ffffff" : "#0b0f17"; g.strokeStyle = d.color; g.lineWidth = 2;
          g.beginPath(); g.arc(k[0], k[1], 9, 0, Math.PI * 2); g.fill(); g.stroke();
          g.beginPath(); g.arc(k[0], k[1], 4.5, -Math.PI * 0.9, Math.PI * 0.55); g.stroke();
          g.beginPath(); g.moveTo(k[0] - 4.2, k[1] - 3.6); g.lineTo(k[0] - 4.6, k[1] + 0.6); g.lineTo(k[0] - 1, k[1] - 1.6); g.fillStyle = d.color; g.fill();
          if (d.rot) {
            g.font = "600 10px -apple-system, BlinkMacSystemFont, 'Trebuchet MS', Roboto, sans-serif"; g.textAlign = "left"; g.textBaseline = "middle";
            g.fillStyle = d.color; g.fillText(`${Math.round(d.rot)}°`, k[0] + 13, k[1]);
          }
        }
        if (d.id === this.selected || d === this.pending || (this.multi && this.multi.has(d.id))) {
          // Handles, clear to grab: a glowing halo, a white knob ringed in the drawing's colour, a dot inside.
          this.handles(d, pts).forEach(([a, b], i) => {
            const side = d.tool === "rectangle" && i >= 4 && g.roundRect;
            g.setLineDash([]);
            g.fillStyle = alpha(d.color, 0.22);
            g.beginPath(); g.arc(a, b, 11, 0, Math.PI * 2); g.fill();
            g.save();
            g.shadowColor = "rgba(0, 0, 0, 0.45)"; g.shadowBlur = 6; g.shadowOffsetY = 1;
            g.fillStyle = "#ffffff"; g.strokeStyle = d.color; g.lineWidth = 2.5;
            g.beginPath();
            // A rectangle's side handles are small squares (its corners round), as on Topstep.
            if (side) g.roundRect(a - 5.5, b - 5.5, 11, 11, 3); else g.arc(a, b, 6, 0, Math.PI * 2);
            g.fill();
            g.shadowColor = "transparent"; g.stroke();
            g.restore();
            g.fillStyle = d.color;
            g.beginPath(); g.arc(a, b, 2.2, 0, Math.PI * 2); g.fill();
          });
        }
        g.restore();
      });
      g.restore();
    }

    font(d, size) {
      // Topstep's chart look: a condensed face, bold and slanted (each drawing can still turn bold / italic off).
      return `${d.italic ? "italic " : ""}${d.bold ? "700 " : "500 "}${size || d.fontSize || 12}px "Roboto Condensed", "Arial Narrow", "Helvetica Neue Condensed", "Sofia Sans Condensed", sans-serif`;
    }

    /** Lines of `text` that fit `max` pixels when wrapping. */
    lines(g, text, max) {
      const out = [];
      String(text).split("\n").forEach((para) => {
        if (!max) { out.push(para); return; }
        let line = "";
        para.split(" ").forEach((word) => {
          const next = line ? line + " " + word : word;
          if (line && g.measureText(next).width > max) { out.push(line); line = word; } else line = next;
        });
        out.push(line);
      });
      return out;
    }

    /** A text block at (x, y) with the drawing's font, background and border; returns its box. */
    textBlock(g, d, text, x, y, align = "left", base = "top", maxWidth = 0, dry = false) {
      if (!text) return null;
      g.save();
      g.setLineDash([]);
      g.font = this.font(d);
      const size = d.fontSize || 12, lh = Math.round(size * 1.3), pad = d.textBg || d.textBorder ? 6 : 0;
      const rows = this.lines(g, text, d.wrap ? Math.max(60, maxWidth || 240) : 0);
      const tw = Math.max(...rows.map((r) => g.measureText(r).width)), th = rows.length * lh;
      const bx = align === "center" ? x - tw / 2 - pad : align === "right" ? x - tw - pad * 2 : x;
      const by = base === "middle" ? y - th / 2 - pad : base === "bottom" ? y - th - pad * 2 : y;
      if (dry) { g.restore(); return { x: bx, y: by, w: tw + pad * 2, h: th + pad * 2 }; }
      if (d.textBg) { g.fillStyle = d.textBgColor; g.fillRect(bx, by, tw + pad * 2, th + pad * 2); }
      if (d.textBorder) { g.strokeStyle = d.textBorderColor; g.lineWidth = 1; g.strokeRect(bx + 0.5, by + 0.5, tw + pad * 2, th + pad * 2); }
      g.textBaseline = "top"; g.textAlign = "left";
      // On whole device pixels: no letter smeared over two.
      const dpr = this.dpr || 1, snap = (v) => Math.round(v * dpr) / dpr;
      rows.forEach((r, i) => {
        const tx = snap(bx + pad), ty = snap(by + pad + i * lh + (lh - size) / 2);
        g.fillStyle = d.textColor || d.color;
        g.fillText(r, tx, ty);
      });
      g.restore();
      return { x: bx, y: by, w: tw + pad * 2, h: th + pad * 2 };
    }

    /** A curve's text written along it, letter by letter (left to right whatever way it was drawn), at its
     *  left end, middle or right end and over, on or under it as the "Văn bản" options say; longer text runs on
     *  past the ends along their direction. Returns the curve as points with their distance along it, the stretch
     *  the text covers (so a curve with text ON it can leave a gap there) and the painting, done after the curve. */
    curveText(g, d, a, k, c) {
      // The curve sampled, with arc length.
      const N = 64, poly = [];
      let s = 0;
      for (let i = 0; i <= N; i++) {
        const t = i / N, u = 1 - t;
        const x = u * u * a[0] + 2 * u * t * k[0] + t * t * c[0], y = u * u * a[1] + 2 * u * t * k[1] + t * t * c[1];
        if (i) s += Math.hypot(x - poly[i - 1].x, y - poly[i - 1].y);
        poly.push({ x, y, s });
      }
      const len = s;
      if (len < 4) return null;
      // Read left to right: walk from the left end.
      const rev = a[0] > c[0], at = (v) => (rev ? len - v : v);
      /** Point and direction (reading way) at distance v from the reading start; straight on past the ends. */
      const pos = (v) => {
        const sv = Math.max(0, Math.min(len, at(v)));
        let i = 1;
        while (i < N && poly[i].s < sv) i++;
        const p = poly[i - 1], q = poly[i], f = q.s > p.s ? (sv - p.s) / (q.s - p.s) : 0;
        let dx = q.x - p.x, dy = q.y - p.y;
        if (rev) { dx = -dx; dy = -dy; }
        const ang = Math.atan2(dy, dx), x = p.x + (q.x - p.x) * f, y = p.y + (q.y - p.y) * f;
        const over = v < 0 ? v : v > len ? v - len : 0;
        return { x: x + Math.cos(ang) * over, y: y + Math.sin(ang) * over, ang };
      };
      g.save();
      g.font = this.font(d);
      const size = d.fontSize || 12, lh = Math.round(size * 1.3), pad = d.textBg || d.textBorder ? 4 : 0;
      const rows = String(d.text).split("\n").filter((r) => r.length);
      if (!rows.length) { g.restore(); return null; }
      const widths = rows.map((r) => g.measureText(r).width), tw = Math.max(...widths);
      g.restore();
      // Where each row starts along the curve, and how far off it (negative = above).
      const startOf = (w) => (d.textH === "left" ? 4 : d.textH === "right" ? len - 4 - w : (len - w) / 2);
      const n = rows.length, gapPx = 4 + pad;
      const offOf = (i) => (d.textV === "bottom" ? gapPx + size / 2 + i * lh
        : d.textV === "middle" ? (i - (n - 1) / 2) * lh
          : -(gapPx + size / 2) - (n - 1 - i) * lh);
      const s0 = startOf(tw), from = at(Math.max(0, s0 - 6)), to = at(Math.min(len, s0 + tw + 6));
      return {
        poly,
        from: d.textV === "middle" ? Math.min(from, to) : Infinity,
        to: d.textV === "middle" ? Math.max(from, to) : -Infinity,
        draw: () => {
          g.save();
          g.setLineDash([]);
          g.font = this.font(d); g.textAlign = "center"; g.textBaseline = "middle";
          rows.forEach((row, i) => {
            const off = offOf(i);
            let v = startOf(widths[i]);
            const glyphs = [...row].map((ch) => {
              const cw = g.measureText(ch).width, m = pos(v + cw / 2);
              v += cw;
              // Off the curve along its normal (left of the reading way is up).
              return { ch, cw, x: m.x - Math.sin(m.ang) * off, y: m.y + Math.cos(m.ang) * off, ang: m.ang };
            });
            if (d.textBg || d.textBorder) {
              glyphs.forEach((q) => {
                g.save(); g.translate(q.x, q.y); g.rotate(q.ang);
                if (d.textBg) { g.fillStyle = d.textBgColor; g.fillRect(-q.cw / 2 - 0.6, -size / 2 - pad, q.cw + 1.2, size + pad * 2); }
                g.restore();
              });
            }
            g.fillStyle = d.textColor || d.color;
            glyphs.forEach((q) => { g.save(); g.translate(q.x, q.y); g.rotate(q.ang); g.fillText(q.ch, 0, 0.5); g.restore(); });
          });
          g.restore();
        },
      };
    }

    /** A line width of at least one device pixel, in whole device pixels (a 0.5px line on a normal
     * screen was a blurred half pixel). */
    lw(width) {
      const dpr = this.dpr || 1;
      return Math.max(1, Math.round((width || 1) * dpr)) / dpr;
    }

    paintOne(g, d, pts, w, h) {
      const dg = this.host.digits();
      const color = d.color;
      const width = this.lw(d.width);
      g.strokeStyle = color; g.fillStyle = color; g.lineWidth = width; g.setLineDash(DASH[d.style] || []);
      g.lineCap = "butt"; g.lineJoin = "round";
      g.font = "11px -apple-system, BlinkMacSystemFont, 'Trebuchet MS', Roboto, Ubuntu, sans-serif"; g.textBaseline = "bottom"; g.textAlign = "left";
      // Points on the device pixel grid (centred on a pixel for an odd number of pixels): sharp lines.
      const dpr = this.dpr || 1, odd = Math.round(width * dpr) % 2 === 1;
      const px = (v) => (Math.round(v * dpr - (odd ? 0.5 : 0)) + (odd ? 0.5 : 0)) / dpr;
      // A line with text on it is cut where the text sits (TradingView's look): `gap` is the text's box.
      let gap = null;
      const lineTo = (pp) => {
        const path = () => { g.beginPath(); g.moveTo(px(pp[0][0]), px(pp[0][1])); pp.slice(1).forEach((p) => g.lineTo(px(p[0]), px(p[1]))); };
        if (!gap) { path(); g.stroke(); return; }
        g.save();
        g.beginPath(); g.rect(-1e5, -1e5, 2e5, 2e5);
        if (gap.poly) {
          // Text slanted along the line: its turned box cut out of the line.
          g.moveTo(gap.poly[0][0], gap.poly[0][1]); gap.poly.slice(1).forEach((q) => g.lineTo(q[0], q[1])); g.closePath();
        } else g.rect(gap.x - 5, gap.y - 2, gap.w + 10, gap.h + 4);
        g.clip("evenodd");
        path(); g.stroke();
        g.restore();
      };
      // A label: rounded, a hair of shadow, the text centred in it. (x, y) = its bottom-left as before.
      const tag = (text, x, y, bg, fg = "#fff", align = "left") => {
        g.save(); g.setLineDash([]); g.font = "600 11px -apple-system, BlinkMacSystemFont, 'Trebuchet MS', Roboto, Ubuntu, sans-serif";
        const tw = g.measureText(text).width + 14, th = 19;
        const left = align === "right" ? x - tw : align === "center" ? x - tw / 2 : x, top = y - th + 1;
        g.shadowColor = "rgba(0, 0, 0, 0.28)"; g.shadowBlur = 6; g.shadowOffsetY = 1;
        g.fillStyle = bg; g.beginPath(); g.roundRect(left, top, tw, th, 5); g.fill();
        g.shadowColor = "transparent";
        g.strokeStyle = "rgba(255, 255, 255, 0.14)"; g.lineWidth = 1; g.stroke();
        g.fillStyle = fg; g.textAlign = "left"; g.textBaseline = "middle"; g.fillText(text, left + 7, top + th / 2 + 0.5);
        g.restore();
      };
      const arrowHead = (a, b, size = 10) => {
        const ang = Math.atan2(b[1] - a[1], b[0] - a[0]);
        g.save(); g.setLineDash([]); g.beginPath();
        g.moveTo(b[0], b[1]);
        g.lineTo(b[0] - size * Math.cos(ang - 0.45), b[1] - size * Math.sin(ang - 0.45));
        g.lineTo(b[0] - size * Math.cos(ang + 0.45), b[1] - size * Math.sin(ang + 0.45));
        g.closePath(); g.fill(); g.restore();
      };
      // The drawing's own text, placed by its "Văn bản" options.
      const caption = (l, t, r, b, dry = false) => {
        if (!d.text || d.tool === "text") return null;
        const x = d.textH === "left" ? l + 4 : d.textH === "right" ? r - 4 : (l + r) / 2;
        const y = d.textV === "bottom" ? b + 4 : d.textV === "middle" ? (t + b) / 2 : t - 4;
        return this.textBlock(g, d, d.text, x, y, d.textH === "left" ? "left" : d.textH === "right" ? "right" : "center", d.textV === "bottom" ? "top" : d.textV === "middle" ? "middle" : "bottom", Math.abs(r - l), dry);
      };
      // The text's box before the line is drawn, so the line leaves room for it.
      const gapFor = (l, t, r, b) => { gap = caption(l, t, r, b, true); };
      // A sloping line's text: slanted along it (read left to right whatever way the line was drawn), at its left
      // end, middle or right end and over, on or under it as the "Văn bản" options say.
      const slanted = (a, b, dry = false) => {
        if (!d.text) return null;
        const [L, R] = a[0] <= b[0] ? [a, b] : [b, a], len = Math.hypot(R[0] - L[0], R[1] - L[1]);
        if (len < 2) return null;
        const ang = Math.atan2(R[1] - L[1], R[0] - L[0]), cos = Math.cos(ang), sin = Math.sin(ang);
        const along = d.textH === "left" ? 4 : d.textH === "right" ? len - 4 : len / 2;
        const ox = L[0] + cos * along, oy = L[1] + sin * along;
        const align = d.textH === "left" ? "left" : d.textH === "right" ? "right" : "center";
        const base = d.textV === "bottom" ? "top" : d.textV === "middle" ? "middle" : "bottom", y0 = d.textV === "bottom" ? 4 : d.textV === "middle" ? 0 : -4;
        if (dry) {
          const bx = this.textBlock(g, d, d.text, 0, y0, align, base, len, true);
          if (!bx) return null;
          const turn = (x, y) => [ox + x * cos - y * sin, oy + x * sin + y * cos];
          return { poly: [turn(bx.x - 5, bx.y - 2), turn(bx.x + bx.w + 5, bx.y - 2), turn(bx.x + bx.w + 5, bx.y + bx.h + 2), turn(bx.x - 5, bx.y + bx.h + 2)] };
        }
        g.save(); g.translate(ox, oy); g.rotate(ang);
        const box = this.textBlock(g, d, d.text, 0, y0, align, base, len);
        g.restore();
        return box;
      };
      const [p0, p1] = pts;
      switch (d.tool) {
        case "trendLine": case "arrow": case "arrowMarker": {
          let a = p0, b = p1;
          if (d.tool === "trendLine" && d.extend !== "none") {
            const dx = b[0] - a[0], dy = b[1] - a[1], k = dx || dy ? 4000 / Math.hypot(dx, dy) : 0;
            if (d.extend === "left" || d.extend === "both") a = [a[0] - dx * k, a[1] - dy * k];
            if (d.extend === "right" || d.extend === "both") b = [b[0] + dx * k, b[1] + dy * k];
          }
          gap = slanted(p0, p1, true);
          lineTo([a, b]);
          gap = null;
          if (d.tool !== "trendLine") arrowHead(p0, p1, d.tool === "arrowMarker" ? 14 : 10);
          if (d.mid) { g.strokeStyle = d.midColor; g.setLineDash(DASH[d.midStyle]); const mx = (p0[0] + p1[0]) / 2, my = (p0[1] + p1[1]) / 2; lineTo([[mx - 6, my], [mx + 6, my]]); }
          slanted(p0, p1);
          break;
        }
        case "trendRay": {
          const dx = p1[0] - p0[0], dy = p1[1] - p0[1], k = dx || dy ? 4000 / Math.hypot(dx, dy) : 0;
          gap = slanted(p0, p1, true);
          lineTo([p0, [p0[0] + dx * k, p0[1] + dy * k]]);
          gap = null;
          slanted(p0, p1);
          break;
        }
        case "horizontalLine": gapFor(0, p0[1], w, p0[1]); lineTo([[0, p0[1]], [w, p0[1]]]); gap = null; tag(d.pts[0].p.toFixed(dg), w - 4, p0[1] - 1, color, "#fff", "right"); caption(0, p0[1], w, p0[1]); break;
        case "horizontalRay": gapFor(p0[0], p0[1], w, p0[1]); lineTo([p0, [w, p0[1]]]); gap = null; tag(d.pts[0].p.toFixed(dg), w - 4, p0[1] - 1, color, "#fff", "right"); caption(p0[0], p0[1], w, p0[1]); break;
        case "verticalLine": gapFor(p0[0], 20, p0[0], 20); lineTo([[p0[0], 0], [p0[0], h]]); gap = null; caption(p0[0], 20, p0[0], 20); break;
        case "rectangle": {
          let l = Math.min(p0[0], p1[0]), r = Math.max(p0[0], p1[0]);
          const t = Math.min(p0[1], p1[1]), b = Math.max(p0[1], p1[1]);
          if (d.extend === "left" || d.extend === "both") l = 0;
          if (d.extend === "right" || d.extend === "both") r = w;
          if (d.fill) { g.fillStyle = alpha(d.fillColor, d.fillOpacity / 100); g.fillRect(l, t, r - l, b - t); }
          // "Bỏ viền": the fill only (a zone), no outline.
          if (!d.noBorder || !d.fill) g.strokeRect(px(l), px(t), Math.round(r - l), Math.round(b - t));
          if (d.mid) {
            // Its text in the middle: the 50 % line broken around it.
            if (d.textV === "middle") gapFor(l, t, r, b);
            g.strokeStyle = d.midColor; g.setLineDash(DASH[d.midStyle]); lineTo([[l, (t + b) / 2], [r, (t + b) / 2]]);
            gap = null;
          }
          caption(l, t, r, b);
          break;
        }
        case "ellipse": {
          g.beginPath(); g.ellipse((p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2, Math.abs(p1[0] - p0[0]) / 2, Math.abs(p1[1] - p0[1]) / 2, 0, 0, Math.PI * 2);
          if (d.fill) { g.fillStyle = alpha(d.fillColor, d.fillOpacity / 100); g.fill(); }
          g.stroke();
          caption(Math.min(p0[0], p1[0]), Math.min(p0[1], p1[1]), Math.max(p0[0], p1[0]), Math.max(p0[1], p1[1]));
          break;
        }
        case "path": case "brush":
          g.lineJoin = "round"; g.lineCap = "round"; lineTo(pts); break;
        case "curve": {
          g.lineCap = "round";
          if (pts.length < 3) { lineTo(pts); break; }
          const k = curveCtrl(pts[0], pts[1], pts[2]);
          // The text bends along the curve; on it ("giữa"), the curve is left out where the text sits.
          const cut = d.text ? this.curveText(g, d, pts[0], k, pts[2]) : null;
          if (!cut) { g.beginPath(); g.moveTo(pts[0][0], pts[0][1]); g.quadraticCurveTo(k[0], k[1], pts[2][0], pts[2][1]); g.stroke(); }
          else {
            g.beginPath();
            let on = false;
            cut.poly.forEach((q) => {
              const out = q.s < cut.from || q.s > cut.to;
              if (out && !on) g.moveTo(q.x, q.y); else if (out) g.lineTo(q.x, q.y);
              on = out;
            });
            g.stroke();
            cut.draw();
          }
          break;
        }
        case "elliottImpulse": case "elliottCorrection": case "headShoulders": case "trianglePattern": {
          if (d.fill && pts.length >= 3) {
            g.beginPath(); g.moveTo(pts[0][0], pts[0][1]); pts.slice(1).forEach((p) => g.lineTo(p[0], p[1])); g.closePath();
            g.fillStyle = alpha(d.fillColor, d.fillOpacity / 100); g.fill();
          }
          lineTo(pts);
          const labels = TOOLS[d.tool].labels;
          g.font = this.font(d);
          pts.forEach((p, i) => {
            if (!labels[i]) return;
            const up = i === 0 ? p[1] > (pts[1] || p)[1] : p[1] <= pts[i - 1][1];
            g.textAlign = "center"; g.textBaseline = up ? "bottom" : "top"; g.fillStyle = d.textColor || color;
            g.fillText(labels[i], p[0], up ? p[1] - 4 : p[1] + 4);
          });
          g.strokeStyle = color;
          if (d.tool === "trianglePattern" && pts.length >= 4) { g.setLineDash([4, 3]); lineTo([pts[0], pts[2]]); lineTo([pts[1], pts[3]]); }
          if (d.tool === "headShoulders" && pts.length >= 5) { g.setLineDash([4, 3]); lineTo([pts[2], pts[4]]); }
          break;
        }
        case "fibRetracement": case "fibExtension": this.paintFib(g, d, pts, w, lineTo); break;
        case "longPosition": case "shortPosition": this.paintPosition(g, d, pts, lineTo, tag, width); break;
        case "priceRange": {
          const a = d.pts[0].p, b = d.pts[1].p, diff = b - a;
          const bars = Math.round(this.timeToLogical(d.pts[1].t) - this.timeToLogical(d.pts[0].t));
          const c = diff >= 0 ? "#2962ff" : "#f23645";
          if (d.fill) { g.fillStyle = alpha(c, d.fillOpacity / 100); g.fillRect(p0[0], p0[1], p1[0] - p0[0], p1[1] - p0[1]); }
          g.strokeStyle = alpha(c, 0.85); g.setLineDash([]); g.lineWidth = this.lw(1);
          lineTo([[p0[0], p0[1]], [p1[0], p0[1]]]); lineTo([[p0[0], p1[1]], [p1[0], p1[1]]]);
          g.strokeStyle = c; g.lineWidth = width; g.setLineDash(DASH[d.style] || []);
          lineTo([[(p0[0] + p1[0]) / 2, p0[1]], [(p0[0] + p1[0]) / 2, p1[1]]]);
          g.setLineDash([]);
          g.fillStyle = c; arrowHead([(p0[0] + p1[0]) / 2, p0[1]], [(p0[0] + p1[0]) / 2, p1[1]], 8);
          tag(`${diff >= 0 ? "+" : ""}${diff.toFixed(dg)} (${(diff / a * 100).toFixed(2)}%)  ·  ${bars} nến`, (p0[0] + p1[0]) / 2, Math.max(p0[1], p1[1]) + 24, c, "#fff", "center");
          break;
        }
        case "fixedRangeVolume": case "anchoredVolume": this.paintVolume(g, d, pts, w); break;
        case "text": {
          d._box = this.textBlock(g, d, d.text || "Văn bản", p0[0], p0[1], "left", "middle", 240);
          break;
        }
        default: lineTo(pts);
      }
    }

    /** Fibonacci levels with their own colours, background bands, prices and values. */
    /** How the market went after a position's entry, up to the box's right edge: where price is
     * (or the TP / SL it reached first) and when. Bars are taken as filled at the entry bar. */
    positionProgress(d, target) {
      const bars = this.host.bars ? this.host.bars() : [];
      if (!bars.length) return null;
      const long = d.tool === "longPosition", entry = d.pts[0].p, stop = d.pts[1].p;
      const t0 = d.pts[0].t;
      let i = bars.length - 1;
      while (i > 0 && bars[i - 1].time >= t0) i--;
      if (bars[i].time < t0) return null;
      let price = null, end = null;
      // On to the newest bar while neither is hit: the box grows with the candles.
      for (; i < bars.length; i++) {
        const b = bars[i];
        const hitStop = long ? b.low <= stop : b.high >= stop;
        const hitTarget = long ? b.high >= target : b.low <= target;
        if (hitStop || hitTarget) {
          // Both inside one bar: the level nearer its open came first.
          const first = hitStop && hitTarget ? (Math.abs(b.open - stop) <= Math.abs(b.open - target) ? "stop" : "target") : hitStop ? "stop" : "target";
          return { start: t0, end: b.time, price: first === "stop" ? stop : target, status: first };
        }
        price = b.close; end = b.time;
      }
      return price == null ? null : { start: t0, end, price, status: "run", entry };
    }

    /** Long / short position: one design mirrored for both. A rounded box, the target and stop zones
     * deepening towards their edges, the stretch price has already travelled lit up, a "now" dot,
     * the TP / SL labels, and R:R beside the box at the TP line. */
    paintPosition(g, d, pts, lineTo, tag, width) {
      const dg = this.host.digits();
      const long = d.tool === "longPosition";
      const entry = d.pts[0].p, stop = d.pts[1].p, target = this.target(d);
      const [p0, p1] = pts, ye = p0[1], ys = p1[1], yt = this.y(target);
      if (yt == null) return;
      const prog = this.positionProgress(d, target);
      // Until TP or SL is hit the box stretches with the new candles (and ends at the hit bar).
      const reach = prog ? this.x(prog.end) : null;
      const left = Math.min(p0[0], p1[0]), right = Math.max(p0[0], p1[0], p0[0] + 40, reach != null ? reach + 4 : -Infinity), bw = right - left;
      const top = Math.min(yt, ys), bottom = Math.max(yt, ys);
      const tc = d.targetColor, sc = d.stopColor, side = long ? "#2962ff" : "#f23645";
      const op = d.fill ? d.fillOpacity / 100 : 0;
      const light = document.documentElement.dataset.theme === "light";
      g.setLineDash([]);
      g.save();
      g.beginPath(); g.roundRect(left, top, bw, bottom - top, 7); g.clip();
      // Zones: faint at the entry, deeper at the target / stop edge.
      const zone = (y, c) => {
        const grad = g.createLinearGradient(0, ye, 0, y);
        grad.addColorStop(0, alpha(c, op * 0.35)); grad.addColorStop(1, alpha(c, Math.min(0.9, op * 1.7)));
        g.fillStyle = grad; g.fillRect(left, Math.min(ye, y), bw, Math.abs(y - ye));
      };
      zone(yt, tc); zone(ys, sc);
      // The way price has gone since the entry: lit up between the entry and where price is now.
      let nowX = null, nowY = null;
      if (prog) {
        const x0 = Math.max(left, this.x(prog.start) ?? left), x1 = Math.min(right, (this.x(prog.end) ?? right) + 3);
        nowY = this.y(prog.price);
        if (nowY != null && x1 > x0) {
          const good = long ? prog.price >= entry : prog.price <= entry;
          const c = good ? tc : sc;
          const grad = g.createLinearGradient(x0, 0, x1, 0);
          grad.addColorStop(0, alpha(c, 0.16)); grad.addColorStop(1, alpha(c, 0.5));
          g.fillStyle = grad; g.fillRect(x0, Math.min(ye, nowY), x1 - x0, Math.abs(nowY - ye));
          g.strokeStyle = alpha(c, 0.95); g.lineWidth = this.lw(1); lineTo([[x0, nowY], [x1, nowY]]);
          nowX = x1;
        }
      }
      g.restore();
      // Frame and the target / stop edges.
      g.strokeStyle = light ? "rgba(0, 0, 0, 0.10)" : "rgba(255, 255, 255, 0.10)"; g.lineWidth = 1;
      g.beginPath(); g.roundRect(left + 0.5, top + 0.5, bw - 1, bottom - top - 1, 7); g.stroke();
      g.lineWidth = this.lw(1);
      // The drawing's dash (solid, dashed, dotted) on its target, stop and entry lines.
      g.setLineDash(DASH[d.style] || []);
      g.strokeStyle = tc; lineTo([[left + 6, yt], [right - 6, yt]]);
      g.strokeStyle = sc; lineTo([[left + 6, ys], [right - 6, ys]]);
      // Entry: the side's colour, ends rounded off with dots.
      g.strokeStyle = side; g.lineWidth = Math.max(width, this.lw(1.5)); lineTo([[left, ye], [right, ye]]);
      g.setLineDash([]);
      g.fillStyle = side;
      [left, right].forEach((x) => { g.beginPath(); g.arc(x, ye, 2.5, 0, Math.PI * 2); g.fill(); });
      // Now: a dot with a halo where price is (or where it hit TP / SL).
      if (nowX != null && nowY != null) {
        const c = prog.status === "stop" ? sc : prog.status === "target" ? tc : (long ? prog.price >= entry : prog.price <= entry) ? tc : sc;
        g.fillStyle = alpha(c, 0.25); g.beginPath(); g.arc(nowX, nowY, 7, 0, Math.PI * 2); g.fill();
        g.fillStyle = c; g.beginPath(); g.arc(nowX, nowY, 3.5, 0, Math.PI * 2); g.fill();
        g.strokeStyle = light ? "#fff" : "#0b0f17"; g.lineWidth = 1.5; g.stroke();
      }
      // Labels outside the box, the same way round for buys and sells: short, no prices, and faint
      // unless the position is picked or under the mouse.
      const risk = Math.abs(entry - stop), reward = Math.abs(target - entry);
      const rr = risk ? reward / risk : 0;
      const pct = (v) => (v / entry * 100).toFixed(2) + "%";
      const mid = (left + right) / 2;
      const active = d.id === this.selected || d.id === this.hoverId || d === this.pending;
      g.globalAlpha = active ? 1 : 0.42;
      // TP just under its line (inside the box for a buy, under it for a sell); SL outside its edge.
      tag(`▲ +${reward.toFixed(dg)}  (${pct(reward)})`, mid, yt + 24, tc, "#fff", "center");
      tag(`▼ −${risk.toFixed(dg)}  (${pct(risk)})`, mid, ys < ye ? ys - 7 : ys + 26, sc, "#fff", "center");
      // Only R:R beside the box, level with the TP line; ✓ / ✕ once TP or SL is hit.
      const done = prog && prog.status === "target" ? "  ✓" : prog && prog.status === "stop" ? "  ✕" : "";
      g.save();
      g.setLineDash([]);
      g.font = "700 12px -apple-system, BlinkMacSystemFont, 'Trebuchet MS', Roboto, Ubuntu, sans-serif";
      g.textAlign = "left"; g.textBaseline = "middle";
      g.fillStyle = light ? "#000000" : "#ffffff";
      g.fillText(`R:R ${rr.toFixed(2)}${done}`, right + 6, yt);
      g.restore();
      g.globalAlpha = 1;
    }

    paintFib(g, d, pts, w, lineTo) {
      const dg = this.host.digits();
      const f = d.fib || this.defaults(d.tool).fib;
      let price, left, right;
      if (d.tool === "fibRetracement") {
        const a = d.pts[0].p, b = d.pts[1].p;
        price = (lv) => (f.reverse ? a + (b - a) * lv : b + (a - b) * lv);
        left = Math.min(pts[0][0], pts[1][0]); right = Math.max(pts[0][0], pts[1][0]);
        if (f.trend) { g.save(); g.setLineDash([3, 3]); g.strokeStyle = alpha(d.color, 0.6); g.lineWidth = this.lw(1); lineTo([pts[0], pts[1]]); g.restore(); }
      } else {
        lineTo(pts.slice(0, 3));
        if (pts.length < 3) return;
        const [a, b, c] = d.pts.map((p) => p.p);
        price = (lv) => (f.reverse ? c - (b - a) * lv : c + (b - a) * lv);
        left = Math.min(pts[2][0], pts[1][0]); right = Math.max(pts[2][0], pts[1][0]) + 60;
      }
      // "Kéo dài": the levels run to the left and/or right edge of the chart.
      if (f.extendLeft) left = 0;
      if (f.extendRight) right = w;
      const levels = f.levels.filter((l) => l.on).sort((m, n) => m.v - n.v);
      const colorOf = (l) => (f.oneColorOn ? f.oneColor : l.color);
      if (f.bg) {
        for (let i = 1; i < levels.length; i++) {
          const y1 = this.y(price(levels[i - 1].v)), y2 = this.y(price(levels[i].v));
          if (y1 == null || y2 == null) continue;
          g.fillStyle = alpha(colorOf(levels[i]), f.bgOpacity / 100);
          g.fillRect(left, Math.min(y1, y2), right - left, Math.abs(y2 - y1));
        }
      }
      g.font = `${f.fontSize || 11}px -apple-system, BlinkMacSystemFont, 'Trebuchet MS', Roboto, Ubuntu, sans-serif`;
      levels.forEach((l) => {
        const v = price(l.v), yy = this.y(v);
        if (yy == null) return;
        g.strokeStyle = colorOf(l); g.lineWidth = this.lw(d.width); g.setLineDash(DASH[d.style] || []);
        lineTo([[left, yy], [right, yy]]);
        const label = [f.values ? String(l.v) : "", f.prices ? `(${v.toFixed(dg)})` : ""].filter(Boolean).join(" ");
        if (!label) return;
        g.fillStyle = colorOf(l); g.textBaseline = "middle";
        if (f.labelSide === "right") {
          if (f.extendRight) { g.textAlign = "right"; g.fillText(label, w - 4, yy - 7); } else { g.textAlign = "left"; g.fillText(label, right + 4, yy); }
        } else if (f.extendLeft) { g.textAlign = "left"; g.fillText(label, 4, yy - 7); } else { g.textAlign = "right"; g.fillText(label, left - 4, yy); }
      });
    }

    /** Volume by price over the bars between the points (to the last bar when anchored). */
    paintVolume(g, d, pts, w) {
      const bars = this.host.bars();
      const l0 = Math.max(0, Math.round(this.timeToLogical(d.pts[0].t)));
      const l1 = d.tool === "anchoredVolume" ? bars.length - 1 : Math.min(bars.length - 1, Math.round(this.timeToLogical(d.pts[1].t)));
      const from = Math.min(l0, l1), to = Math.max(l0, l1);
      if (to - from < 1) return;
      let hi = -Infinity, lo = Infinity;
      for (let i = from; i <= to; i++) { hi = Math.max(hi, bars[i].high); lo = Math.min(lo, bars[i].low); }
      const rows = 24, step = (hi - lo) / rows || 1, vol = new Array(rows).fill(0), up = new Array(rows).fill(0);
      for (let i = from; i <= to; i++) {
        const b = bars[i], v = b.volume || (b.high - b.low) || 1;
        const r0 = Math.max(0, Math.floor((b.low - lo) / step)), r1 = Math.min(rows - 1, Math.floor((b.high - lo) / step));
        for (let r = r0; r <= r1; r++) { vol[r] += v / (r1 - r0 + 1); if (b.close >= b.open) up[r] += v / (r1 - r0 + 1); }
      }
      const max = Math.max(...vol), poc = vol.indexOf(max);
      const left = this.host.chart.timeScale().logicalToCoordinate(from), right = d.tool === "anchoredVolume" ? w : this.host.chart.timeScale().logicalToCoordinate(to);
      if (left == null || right == null) return;
      const width = Math.max(30, (right - left) * 0.35);
      g.setLineDash([]);
      for (let r = 0; r < rows; r++) {
        const yTop = this.y(lo + (r + 1) * step), yBot = this.y(lo + r * step);
        if (yTop == null || yBot == null) continue;
        const len = vol[r] / max * width, upLen = up[r] / max * width;
        g.fillStyle = alpha("#2962ff", r === poc ? 0.75 : 0.4); g.fillRect(left, yTop + 0.5, upLen, yBot - yTop - 1);
        g.fillStyle = alpha("#f23645", r === poc ? 0.75 : 0.4); g.fillRect(left + upLen, yTop + 0.5, len - upLen, yBot - yTop - 1);
      }
      const yPoc = this.y(lo + (poc + 0.5) * step);
      g.strokeStyle = "#ff9800"; g.lineWidth = 1; g.beginPath(); g.moveTo(left, yPoc); g.lineTo(right, yPoc); g.stroke();
      if (d.tool === "fixedRangeVolume") { g.strokeStyle = alpha(d.color, 0.6); g.setLineDash([3, 3]); g.strokeRect(left, this.y(hi), right - left, this.y(lo) - this.y(hi)); }
      else { g.strokeStyle = d.color; g.setLineDash(DASH[d.style] || []); g.beginPath(); g.moveTo(pts[0][0], pts[0][1] - 30); g.lineTo(pts[0][0], pts[0][1] + 30); g.stroke(); }
      g.setLineDash([]);
    }
  }

  window.AurumDrawings = Drawings;
})();
