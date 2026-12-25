(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});

  /// SVG chart/gauge helpers shared by the dashboard views.

  function pt(cx, cy, r, deg) {
    const a = (deg * Math.PI) / 180;
    return [cx + r * Math.cos(a), cy - r * Math.sin(a)];
  }

  /// SVG arc path from startDeg to endDeg (mathematical angles, drawn clockwise on screen).
  function arcPath(cx, cy, r, startDeg, endDeg) {
    const a = pt(cx, cy, r, startDeg);
    const b = pt(cx, cy, r, endDeg);
    const large = Math.abs(startDeg - endDeg) > 180 ? 1 : 0;
    return `M ${a[0].toFixed(2)} ${a[1].toFixed(2)} A ${r} ${r} 0 ${large} 1 ${b[0].toFixed(2)} ${b[1].toFixed(2)}`;
  }

  const GAUGE_START = 205;
  const GAUGE_END = -25;

  const GAUGES = [
    { pid: 0x0C, title: 'دور موتور', unit: 'RPM', min: 0, max: 8000, color: '#0EA5C6', icon: 'gauge', cls: 'g-rpm' },
    { pid: 0x0D, title: 'سرعت خودرو', unit: 'km/h', min: 0, max: 240, color: '#2563EB', icon: 'car', cls: 'g-speed' },
    { pid: 0x05, title: 'دمای آب', unit: '°C', min: 40, max: 130, color: '#D97706', icon: 'thermo', cls: 'g-temp' },
    { pid: -1, title: 'ولتاژ باتری', unit: 'V', min: 10, max: 16, color: '#16A34A', icon: 'bolt', cls: 'g-volt' },
  ];

  function clamp01(x) { return Math.max(0, Math.min(1, x)); }

  function gaugePct(def, value) {
    if (value == null || !isFinite(value)) return 0;
    return clamp01((value - def.min) / (def.max - def.min));
  }

  /// The full gauge card body (track + value arc + centered readout).
  function gaugeSVG(def, value) {
    const has = value != null && isFinite(value);
    const pct = gaugePct(def, value);
    const track = arcPath(90, 104, 66, GAUGE_START, GAUGE_END);
    const valueText = has ? CD.FaFormat.value(def.pid, value) : '—';
    const offset = 100 - pct * 100;
    return `<svg class="gauge-svg" viewBox="0 0 180 150" role="img" aria-label="${def.title}">
      <path d="${track}" class="gauge-track" pathLength="100" />
      <path d="${track}" class="gauge-fill" data-gauge-fill="${def.pid}" pathLength="100"
            stroke-dasharray="100" stroke-dashoffset="${offset.toFixed(2)}" />
      <text x="90" y="96" text-anchor="middle" class="gauge-value" data-gauge-value="${def.pid}">${valueText}</text>
      <text x="90" y="120" text-anchor="middle" class="gauge-unit">${def.unit}</text>
    </svg>`;
  }

  // MARK: - Sparklines

  function sparkRange(pid, samples) {
    let lo = Infinity, hi = -Infinity;
    for (const s of samples) { if (s.v < lo) lo = s.v; if (s.v > hi) hi = s.v; }
    if (!isFinite(lo)) { lo = 0; hi = 1; }
    const span = Math.max(hi - lo, Math.abs(hi) * 0.08, 1.0);
    const mid = (lo + hi) / 2;
    return [mid - span * 0.65, mid + span * 0.65];
  }

  /// Inner SVG markup for a 84x28 sparkline. Returns a flat baseline when there is too little data.
  function sparkInner(samples, pid) {
    const w = 84, h = 28, padY = 4;
    if (!samples || samples.length < 2) {
      return `<line x1="2" y1="${h / 2}" x2="${w - 2}" y2="${h / 2}" class="spark-empty" />`;
    }
    const [lo, hi] = sparkRange(pid, samples);
    const t0 = samples[0].t, t1 = samples[samples.length - 1].t;
    const span = Math.max(1, t1 - t0);
    const pts = samples.map((s) => {
      const x = 2 + ((s.t - t0) / span) * (w - 4);
      const y = padY + (1 - clamp01((s.v - lo) / (hi - lo))) * (h - padY * 2);
      return `${x.toFixed(1)},${y.toFixed(1)}`;
    });
    return `<polyline points="${pts.join(' ')}" class="spark-line" />`;
  }

  // MARK: - Live line chart

  function chartOption(pid) {
    return CD.ChartOptions.find((o) => o.pid === pid) || CD.ChartOptions[0];
  }

  /// Builds the live line chart SVG. `samples` are {t, v} in ascending time order.
  function chartSVG(option, samples, windowSec) {
    const W = 760, H = 232;
    const left = 54, right = 18, top = 16, bottom = 34;
    const plotW = W - left - right, plotH = H - top - bottom;
    const now = samples.length ? samples[samples.length - 1].t : Date.now();
    const windowMs = windowSec * 1000;
    const cutoff = now - windowMs;
    const visible = (samples || []).filter((s) => s.t >= cutoff - 50);
    const min = option.min, max = option.max;
    const fx = (t) => left + clamp01((t - cutoff) / windowMs) * plotW;
    const fy = (v) => top + (1 - clamp01((v - min) / (max - min))) * plotH;

    let grid = '';
    const yTicks = 4;
    for (let i = 0; i <= yTicks; i++) {
      const val = min + ((max - min) * i) / yTicks;
      const y = fy(val);
      grid += `<line x1="${left}" y1="${y.toFixed(1)}" x2="${W - right}" y2="${y.toFixed(1)}" class="chart-grid" />`;
      grid += `<text x="${left - 8}" y="${(y + 4).toFixed(1)}" text-anchor="end" class="chart-axis">${CD.FaFormat.num(Math.round(val))}</text>`;
    }
    let vlines = '';
    for (let i = 0; i <= 4; i++) {
      const x = left + (plotW * i) / 4;
      vlines += `<line x1="${x.toFixed(1)}" y1="${top}" x2="${x.toFixed(1)}" y2="${H - bottom}" class="chart-vgrid" />`;
    }

    let line = '';
    let area = '';
    let lastDot = '';
    if (visible.length >= 2) {
      const coords = visible.map((s) => [fx(s.t), fy(s.v)]);
      const d = coords.map((c, i) => `${i === 0 ? 'M' : 'L'} ${c[0].toFixed(1)} ${c[1].toFixed(1)}`).join(' ');
      area = `${d} L ${coords[coords.length - 1][0].toFixed(1)} ${H - bottom} L ${coords[0][0].toFixed(1)} ${H - bottom} Z`;
      line = `<path d="${d}" class="chart-line" />`;
      const last = coords[coords.length - 1];
      lastDot = `<circle cx="${last[0].toFixed(1)}" cy="${last[1].toFixed(1)}" r="7" class="chart-dot-halo" />
                 <circle cx="${last[0].toFixed(1)}" cy="${last[1].toFixed(1)}" r="3.6" class="chart-dot" />`;
    }
    const axisLabel = visible.length
      ? `${CD.FaFormat.num(Math.round((now - Math.max(cutoff, visible[0].t)) / 1000))} ثانیه پیش`
      : `${CD.FaFormat.num(windowSec)} ثانیه پیش`;

    return `<svg class="chart-svg" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid meet" role="img" aria-label="نمودار ${option.title}">
      <defs>
        <linearGradient id="chartArea" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stop-color="#0EA5C6" stop-opacity="0.30" />
          <stop offset="100%" stop-color="#0EA5C6" stop-opacity="0.01" />
        </linearGradient>
      </defs>
      ${grid}${vlines}
      <line x1="${left}" y1="${H - bottom}" x2="${W - right}" y2="${H - bottom}" class="chart-axis-line" />
      ${area ? `<path d="${area}" fill="url(#chartArea)" />` : ''}
      ${line}${lastDot}
      <text x="${W - right}" y="${H - 10}" text-anchor="end" class="chart-axis">الان</text>
      <text x="${left}" y="${H - 10}" text-anchor="start" class="chart-axis">${axisLabel}</text>
      ${visible.length < 2 ? `<text x="${left + plotW / 2}" y="${top + plotH / 2}" text-anchor="middle" class="chart-empty">در حال جمع‌آوری داده…</text>` : ''}
    </svg>`;
  }

  CD.Charts = { arcPath, GAUGES, GAUGE_START, GAUGE_END, gaugePct, gaugeSVG, sparkRange, sparkInner, chartOption, chartSVG };
})(typeof window !== 'undefined' ? window : globalThis);
