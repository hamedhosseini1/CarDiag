(function (root) {
  'use strict';
  const CD = root.CD;
  const F = CD.FaFormat, V = CD.Views, Charts = CD.Charts;
  const bridge = root.parsdiag || null;
  const SNAPSHOT = new URLSearchParams(root.location.search).get('snapshot') === '1';

  // ---------------------------------------------------------------------------
  // Persistent preferences
  // ---------------------------------------------------------------------------

  function readPref(key, fallback) {
    try { const v = root.localStorage.getItem(key); return v == null ? fallback : v; } catch (e) { return fallback; }
  }
  function writePref(key, value) {
    try { root.localStorage.setItem(key, String(value)); } catch (e) { /* ignore */ }
  }
  function readSaved() {
    try {
      const raw = root.localStorage.getItem('cd_last_device');
      if (!raw) return null;
      const d = JSON.parse(raw);
      return d && d.kind ? d : null;
    } catch (e) { return null; }
  }

  const savedWindow = parseInt(readPref('cd_chart_window', '60'), 10);
  const savedBaud = parseInt(readPref('cd_serial_baud', '38400'), 10);

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  const state = {
    version: (bridge && bridge.version) || '1.0.0',
    view: 'connect',   // connect | connecting | connected
    tab: 'dashboard',  // dashboard | codes
    isDemo: false,
    deviceName: '', deviceDetail: '',
    protocolName: '', supported: new Set(), vin: '',
    values: {}, history: {},
    readiness: null,
    report: null, codesLoading: false, clearing: false, codesError: null, lastCodesRead: null, freezeFrame: null,
    chartPid: 0x0C,
    chartWindowSec: [30, 60, 90].indexOf(savedWindow) >= 0 ? savedWindow : 60,
    trip: { distanceKm: 0, fuelLiters: 0, time: 0, movingTime: 0 },
    fuelRateLph: 0,
    tripStart: Date.now(), lastIntegration: Date.now(),
    connectSeconds: 0, failure: null, hasRetry: false,
    serial: { picking: false, ports: [], baudRate: [9600, 38400, 115200].indexOf(savedBaud) >= 0 ? savedBaud : 38400 },
    wifi: { host: readPref('cd_wifi_host', '192.168.0.10'), port: readPref('cd_wifi_port', '35000') },
    ble: { scanning: false, devices: [] },
    savedDevice: readSaved(),
    lastAttempt: null,
    modal: null,
    trafficLog: '',
    toasts: [],
  };

  let dtcBank = CD.DtcBank.fallback;
  try {
    const text = bridge && typeof bridge.readDtcText === 'function' ? bridge.readDtcText() : '';
    if (text) {
      const parsed = CD.DtcBank.fromText(text);
      if (parsed.count > 0) dtcBank = parsed;
    }
  } catch (e) { /* keep fallback bank */ }
  state.dtcBank = dtcBank;

  // Web app: load the full Persian DTC bank over HTTP. (The Electron build reads it via the bridge.)
  async function loadDtcBankWeb() {
    if (state.dtcBank.count > 100 || typeof root.fetch !== 'function') return;
    try {
      const res = await root.fetch('data/codes_fa.properties', { cache: 'force-cache' });
      if (!res.ok) return;
      const parsed = CD.DtcBank.fromText(await res.text());
      if (parsed.count > state.dtcBank.count) {
        state.dtcBank = parsed;
        render();
      }
    } catch (e) { /* offline: keep the small fallback bank */ }
  }

  const storage = {
    getItem: (k) => { try { return root.localStorage.getItem(k); } catch (e) { return null; } },
    setItem: (k, v) => { try { root.localStorage.setItem(k, String(v)); } catch (e) { /* ignore */ } },
    removeItem: (k) => { try { root.localStorage.removeItem(k); } catch (e) { /* ignore */ } },
  };

  const client = new CD.Elm327Client({ storage });
  function syncLog() {
    let protocolLabel = '';
    if (client.lastWorkingProtocol > 0) {
      try { protocolLabel = CD.Elm327Protocol.protocolLabel(client.lastWorkingProtocol); } catch (e) { protocolLabel = ''; }
    }
    state.lastWorkingProtocolLabel = protocolLabel;
    state.lastWorkingProtocol = client.lastWorkingProtocol;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  function toast(text, ok) {
    const id = Date.now() + Math.random();
    state.toasts.push({ id, text: String(text || ''), ok: ok !== false });
    const wrap = document.getElementById('toasts');
    if (wrap) wrap.innerHTML = V.toasts(state);
    setTimeout(() => {
      state.toasts = state.toasts.filter((t) => t.id !== id);
      const w = document.getElementById('toasts');
      if (w) w.innerHTML = V.toasts(state);
    }, 3400);
  }

  function saveSaved(device) {
    state.savedDevice = device;
    try { root.localStorage.setItem('cd_last_device', JSON.stringify(device)); } catch (e) { /* ignore */ }
  }

  function resetTrip() {
    state.trip = { distanceKm: 0, fuelLiters: 0, time: 0, movingTime: 0 };
    state.fuelRateLph = 0;
    state.tripStart = Date.now();
    state.lastIntegration = Date.now();
  }

  function resetSession() {
    state.values = {};
    state.history = {};
    state.supported = new Set();
    state.protocolName = '';
    state.vin = '';
    state.readiness = null;
    state.report = null;
    state.freezeFrame = null;
    state.codesError = null;
    state.codesLoading = false;
    state.clearing = false;
    state.lastCodesRead = null;
    resetTrip();
  }

  function scrollToTop() { root.scrollTo(0, 0); }

  // ---------------------------------------------------------------------------
  // Render
  // ---------------------------------------------------------------------------

  function render(opts) {
    opts = opts || {};
    const y = state.view === 'connecting' ? 0 : root.scrollY;
    syncLog();
    state.trafficLog = client.trafficLog;
    if (state.view === 'connecting') state.connectLog = client.trafficLog;
    const { header, body } = V.chrome(state);
    const top = document.getElementById('topbar');
    const main = document.getElementById('main');
    const modalRoot = document.getElementById('modal-root');
    const toasts = document.getElementById('toasts');
    if (top) top.innerHTML = `<div class="topbar-inner">${header}</div>`;
    if (main) {
      main.innerHTML = body;
      // The live DOM cache points at nodes inside #main; rebuild it lazily.
      liveCache = null;
      lastChartHtml = '';
    }
    if (modalRoot) modalRoot.innerHTML = V.modal(state);
    if (toasts) toasts.innerHTML = V.toasts(state);
    document.body.classList.toggle('modal-open', !!state.modal);
    if (opts.top) root.scrollTo(0, 0);
    else if (!state.modal) root.scrollTo(0, y);
    // Keep the diagnostic log tail in view when the modal is open.
    const logBody = document.getElementById('log-body');
    if (logBody) logBody.scrollTop = logBody.scrollHeight;
  }

  // ---------------------------------------------------------------------------
  // Live DOM sync (lightweight; runs on an interval instead of re-rendering)
  // ---------------------------------------------------------------------------

  let lastChartHtml = '';
  let liveCache = null;
  let liveTick = 0;

  /// Resolves the live dashboard nodes once per render instead of scanning the
  /// whole document with querySelectorAll every 300 ms.
  function buildLiveCache() {
    const q = (sel) => document.querySelector(sel);
    const trips = {};
    for (const key of ['distance', 'time', 'avgspeed', 'fuel', 'per100']) {
      trips[key] = q(`[data-trip="${key}"]`);
    }
    liveCache = {
      gauges: Charts.GAUGES.map((g) => ({
        g,
        v: q(`[data-gauge-value="${g.pid}"]`),
        f: q(`[data-gauge-fill="${g.pid}"]`),
      })),
      chartBody: q('[data-chart-body]'),
      chartCurrent: q('.chart-current'),
      pidRows: Array.from(document.querySelectorAll('[data-pid-value]')).map((el) => ({
        el, pid: parseInt(el.dataset.pidValue, 10),
      })),
      sparks: Array.from(document.querySelectorAll('[data-spark]')).map((el) => ({
        el, pid: parseInt(el.dataset.spark, 10),
      })),
      trips,
    };
    return liveCache;
  }

  /// Lightweight live DOM sync. Runs on an interval instead of re-rendering:
  ///  - gauges every tick (300 ms)
  ///  - chart line every other tick (about 2 Hz)
  ///  - the long parameter list, sparklines and trip computer about once per second
  function syncLive(force) {
    if (state.view !== 'connected') return;
    const has = (v) => v != null && isFinite(v);
    state.trip.time = Math.max(0, (Date.now() - state.tripStart) / 1000);
    liveTick += 1;
    const doChart = !!force || liveTick % 2 === 0;
    const doSlow = !!force || liveTick % 3 === 1;

    if (state.tab === 'dashboard') {
      const cache = liveCache || buildLiveCache();
      // Gauges
      for (const { g, v: vEl, f: fEl } of cache.gauges) {
        const val = state.values[g.pid];
        if (vEl) {
          const text = has(val) ? F.value(g.pid, val) : '—';
          if (vEl.textContent !== text) vEl.textContent = text;
        }
        if (fEl) {
          const pct = has(val) ? Charts.gaugePct(g, val) : 0;
          const offset = (100 - pct * 100).toFixed(2);
          if (fEl.getAttribute('stroke-dashoffset') !== offset) {
            fEl.setAttribute('stroke-dashoffset', offset);
          }
        }
      }
      // Chart
      const option = Charts.chartOption(state.chartPid);
      if (doChart && cache.chartBody) {
        const samples = state.history[option.pid] || [];
        const html = Charts.chartSVG(option, samples, state.chartWindowSec);
        if (html !== lastChartHtml) {
          cache.chartBody.innerHTML = html;
          lastChartHtml = html;
        }
      }
      if (cache.chartCurrent) {
        const v = state.values[option.pid];
        const text = has(v) ? `${F.value(option.pid, v)} ${option.unit}` : '';
        if (cache.chartCurrent.textContent !== text) cache.chartCurrent.textContent = text;
      }
      if (doSlow) {
        // PID rows (values)
        for (const { el, pid } of cache.pidRows) {
          const v = state.values[pid];
          const text = has(v) ? F.value(pid, v) : '—';
          if (el.textContent !== text) el.textContent = text;
        }
        // Sparklines
        for (const { el, pid } of cache.sparks) {
          const arr = (state.history[pid] || []).slice(-30);
          const html = V.sparkHTML(pid, arr);
          if (el.dataset.html !== html) {
            el.innerHTML = html;
            el.dataset.html = html;
          }
        }
        // Trip tiles
        const t = state.trip;
        const setTrip = (key, html) => {
          const el = cache.trips[key];
          if (el && el.dataset.html !== html) {
            el.innerHTML = html;
            el.dataset.html = html;
          }
        };
        const avg = t.distanceKm > 0.05 && t.fuelLiters > 0 ? F.num((t.fuelLiters / t.distanceKm * 100).toFixed(1)) : '—';
        const avgSpeed = t.movingTime > 1 ? F.num(Math.round(t.distanceKm / (t.movingTime / 3600))) : F.num(0);
        setTrip('distance', `${F.num(t.distanceKm.toFixed(1))} <small>km</small>`);
        setTrip('time', F.duration(t.time));
        setTrip('avgspeed', `${avgSpeed} <small>km/h</small>`);
        setTrip('fuel', `${F.num(t.fuelLiters.toFixed(2))} <small>L</small>`);
        setTrip('per100', `${avg} <small>L/100km</small>`);
      }
    }

    // Live diagnostic log while its modal is open
    if (state.modal === 'log') {
      const log = client.trafficLog.trim();
      if (log !== state.trafficLog) {
        state.trafficLog = log;
        const bodyEl = document.getElementById('log-body');
        if (bodyEl) {
          bodyEl.innerHTML = log
            ? `<pre id="log-pre">${CD.esc(log)}</pre>`
            : `<div class="log-empty">هنوز ترافیکی ثبت نشده است. پس از تلاش برای اتصال، دستورهای AT و پاسخ‌های دانگل اینجا نمایش داده می‌شوند.</div>`;
          bodyEl.scrollTop = bodyEl.scrollHeight;
        }
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Client callbacks
  // ---------------------------------------------------------------------------

  const TRACKED = new Set([0x0C, 0x0D, 0x05, 0x04, 0x11, 0x0B, -1]);
  const MAX_HISTORY = 150;

  function ingest(pid, value) {
    if (value == null || !isFinite(value)) return;
    const now = Date.now();
    state.values[pid] = value;
    if (TRACKED.has(pid)) {
      const arr = state.history[pid] || (state.history[pid] = []);
      arr.push({ t: now, v: value });
      if (arr.length > MAX_HISTORY) arr.splice(0, arr.length - MAX_HISTORY);
    }
    if (pid === 0x5E) {
      state.fuelRateLph = value;
    } else if (pid === 0x10) {
      if (!state.supported.has(0x5E)) state.fuelRateLph = value * 0.3287;
    }
    if (pid === 0x0D || pid === 0x5E || pid === 0x10) integrateTrip(now);
  }

  function integrateTrip(now) {
    const dt = Math.max(0, Math.min((now - state.lastIntegration) / 1000, 3.0));
    state.lastIntegration = now;
    const speed = state.values[0x0D] || 0;
    if (speed > 0.5) {
      state.trip.distanceKm += speed * dt / 3600;
      state.trip.movingTime += dt;
    }
    state.trip.fuelLiters += state.fuelRateLph * dt / 3600;
  }

  let connectTimer = null;
  function stopConnectTimer() { if (connectTimer) { clearInterval(connectTimer); connectTimer = null; } }

  let liveTimer = null;
  function ensureLiveTimer() {
    if (liveTimer) return;
    liveTimer = setInterval(() => { try { syncLive(); } catch (e) { /* ignore */ } }, 300);
  }

  client.onConnected = (protocolName, supported) => {
    stopConnectTimer();
    state.protocolName = protocolName || '';
    state.supported = supported instanceof Set ? supported : new Set(supported || []);
    state.view = 'connected';
    state.tab = 'dashboard';
    state.failure = null;
    state.hasRetry = false;
    state.connectSeconds = 0;
    resetTrip();
    lastChartHtml = '';
    liveCache = null;
    liveTick = 0;
    ensureLiveTimer();
    render({ top: true });
    setTimeout(() => { if (state.view === 'connected') readCodes(true); }, 300);
  };
  client.onReadiness = (r) => {
    if (state.view !== 'connected') return;
    state.readiness = r;
    render();
  };
  client.onVin = (v) => {
    if (state.view !== 'connected') return;
    state.vin = v;
    render();
  };
  client.onValue = (pid, value) => { ingest(pid, value); };
  client.onDisconnected = () => {
    if (state.view !== 'connected') return;
    stopConnectTimer();
    state.view = 'connect';
    state.tab = 'dashboard';
    resetSession();
    render({ top: true });
    toast('ارتباط با دانگل قطع شد.', false);
  };
  client.onConnectionError = (message) => {
    stopConnectTimer();
    state.view = 'connect';
    state.failure = message || 'اتصال به دانگل برقرار نشد.';
    state.hasRetry = true;
    render({ top: true });
  };

  // ---------------------------------------------------------------------------
  // Connecting
  // ---------------------------------------------------------------------------

  function startConnect(transport, meta, attempt) {
    stopConnectTimer();
    state.failure = null;
    state.hasRetry = false;
    state.lastAttempt = attempt || null;
    resetSession();
    state.isDemo = !!meta.isDemo;
    state.deviceName = meta.name || transport.displayName || '';
    state.deviceDetail = meta.detail || transport.detail || '';
    state.view = 'connecting';
    state.connectSeconds = 0;
    render({ top: true });
    connectTimer = setInterval(() => {
      if (state.view !== 'connecting') { stopConnectTimer(); return; }
      state.connectSeconds += 1;
      render();
    }, 1000);
    client.connect(transport);
  }

  function connectDemo() {
    saveSaved({ kind: 'demo', name: 'حالت نمایشی', detail: 'خودروی شبیه‌سازی‌شده — بدون نیاز به دانگل' });
    startConnect(new CD.SimulatorTransport(),
      { name: 'حالت نمایشی', detail: 'خودروی شبیه‌سازی‌شده — بدون نیاز به دانگل', isDemo: true },
      { kind: 'demo' });
  }

  function connectWifiTo(host, port) {
    host = String(host || '').trim();
    port = parseInt(port, 10);
    if (!host) { toast('نشانی IP آداپتور وای‌فای را وارد کنید.', false); return; }
    if (!(port > 0 && port < 65536)) { toast('شمارهٔ پورت باید بین ۱ تا ۶۵۵۳۵ باشد.', false); return; }
    if (!bridge || !bridge.wifi) { toast('اتصال مستقیم وای‌فای در وب‌اپ ممکن نیست؛ برای دانگل WiFi از نسخهٔ نصب‌شده استفاده کنید.', false); return; }
    state.wifi.host = host; state.wifi.port = String(port);
    writePref('cd_wifi_host', host); writePref('cd_wifi_port', port);
    state.wifi.host = host; state.wifi.port = String(port);
    const name = `دانگل وای‌فای (${host})`;
    const detail = `TCP ${host}:${port}`;
    saveSaved({ kind: 'wifi', name, detail, host, port });
    startConnect(new CD.WiFiTransport({ host, port }), { name, detail, isDemo: false }, { kind: 'wifi', host, port });
  }

  let serialUnsub = null;
  function ensureSerialHooks() {
    if (serialUnsub || !bridge || !bridge.serial) return;
    serialUnsub = bridge.serial.onPorts((ports) => {
      if (!state.serial.picking) return;
      state.serial.ports = Array.isArray(ports) ? ports : [];
      render();
    });
  }

  async function beginSerialPick() {
    if (state.serial.picking) return;
    if (!navigator.serial) {
      toast('Web Serial در این مرورگر در دسترس نیست؛ از Chrome یا Edge نسخهٔ دسکتاپ استفاده کنید.', false);
      return;
    }
    ensureSerialHooks();
    state.lastAttempt = { kind: 'serial' };
    state.serial.picking = true;
    state.serial.ports = [];
    render();
    try {
      const port = await navigator.serial.requestPort();
      state.serial.picking = false;
      state.serial.ports = [];
      const baud = state.serial.baudRate;
      const name = 'دانگل بلوتوث کلاسیک (SPP)';
      const detail = `پورت سریال • ${F.num(baud)} baud`;
      saveSaved({ kind: 'serial', name, detail, baudRate: baud, portName: '' });
      startConnect(new CD.SerialTransport({ port, baudRate: baud, name, detail }), { name, detail, isDemo: false }, { kind: 'serial' });
    } catch (err) {
      state.serial.picking = false;
      state.serial.ports = [];
      render();
      if (!err || err.name !== 'NotFoundError') toast('انتخاب پورت انجام نشد: ' + ((err && err.message) || err), false);
    }
  }

  let bleUnsub = null;
  function ensureBleHooks() {
    if (bleUnsub || !bridge || !bridge.bluetooth) return;
    bleUnsub = bridge.bluetooth.onDevices((devices) => {
      if (!state.ble.scanning) return;
      state.ble.devices = Array.isArray(devices) ? devices : [];
      render();
    });
  }

  async function beginBleScan() {
    if (state.ble.scanning) return;
    if (!navigator.bluetooth) {
      toast('Web Bluetooth در این مرورگر در دسترس نیست؛ از Chrome/Edge استفاده کنید یا حالت نمایشی را امتحان کنید.', false);
      return;
    }
    ensureBleHooks();
    state.lastAttempt = { kind: 'ble' };
    state.ble.scanning = true;
    state.ble.devices = [];
    render();
    try {
      const device = await navigator.bluetooth.requestDevice({
        acceptAllDevices: true,
        optionalServices: CD.BLE_OPTIONAL_SERVICES,
      });
      state.ble.scanning = false;
      state.ble.devices = [];
      const name = device.name || 'دانگل BLE';
      const detail = 'بلوتوث کم‌مصرف (BLE)';
      saveSaved({ kind: 'ble', name, detail });
      startConnect(new CD.BLETransport({ device, name }), { name, detail, isDemo: false }, { kind: 'ble' });
    } catch (err) {
      state.ble.scanning = false;
      state.ble.devices = [];
      render();
      if (!err || err.name !== 'NotFoundError') toast('جستجوی دانگل BLE ناموفق بود: ' + ((err && err.message) || err), false);
    }
  }

  function cancelConnect() {
    stopConnectTimer();
    try { client.cancelConnect(); } catch (e) { /* ignore */ }
    state.view = 'connect';
    state.failure = null;
    render({ top: true });
  }

  function disconnect() {
    stopConnectTimer();
    state.view = 'connect';
    state.tab = 'dashboard';
    resetSession();
    render({ top: true });
    try { client.disconnect(); } catch (e) { /* ignore */ }
  }

  function retryLast() {
    const a = state.lastAttempt;
    if (!a) { render({ top: true }); return; }
    if (a.kind === 'demo') connectDemo();
    else if (a.kind === 'wifi') connectWifiTo(a.host, a.port);
    else if (a.kind === 'serial') beginSerialPick();
    else if (a.kind === 'ble') beginBleScan();
  }

  // ---------------------------------------------------------------------------
  // Fault codes
  // ---------------------------------------------------------------------------

  let codesBusy = false;

  async function readCodes(silent) {
    if (state.view !== 'connected' || codesBusy) return;
    codesBusy = true;
    if (!silent) state.codesLoading = true;
    state.codesError = null;
    if (!silent) render();
    try {
      const report = await client.readAllCodes();
      if (state.view !== 'connected') return;
      state.codesLoading = false;
      state.report = report;
      state.lastCodesRead = new Date();
      render();
      try {
        const frame = await client.readFreezeFrame();
        if (state.view === 'connected') {
          state.freezeFrame = frame;
          if (state.tab === 'codes') render();
        }
      } catch (e) { /* freeze frame is optional */ }
      try {
        const r = await client.refreshReadiness();
        if (r && state.view === 'connected') { state.readiness = r; render(); }
      } catch (e) { /* ignore */ }
    } catch (err) {
      if (state.view !== 'connected') return;
      state.codesLoading = false;
      state.codesError = (err && err.message) ? err.message : String(err);
      render();
    } finally {
      codesBusy = false;
    }
  }

  async function doClearCodes() {
    if (state.view !== 'connected' || state.clearing) return;
    state.modal = null;
    state.clearing = true;
    state.codesError = null;
    render();
    let res;
    try {
      res = await client.clearCodes();
    } catch (e) {
      res = { ok: false, message: (e && e.message) || 'پاک کردن کدها ناموفق بود.' };
    }
    if (state.view !== 'connected') { state.clearing = false; return; }
    state.clearing = false;
    if (res && res.ok) {
      state.freezeFrame = null;
      toast(res.message || 'کدهای خطا با موفقیت پاک شدند.', true);
      render();
      await readCodes(true);
    } else {
      state.codesError = (res && res.message) || 'پاک کردن کدها ناموفق بود.';
      render();
      toast(state.codesError, false);
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  function openTab(tab) {
    if (state.tab === tab) return;
    state.tab = tab;
    render({ top: true });
    if (tab === 'codes' && state.report == null && !state.codesLoading) readCodes(false);
  }

  function openModal(name) {
    if (name === 'log') state.trafficLog = client.trafficLog;
    state.modal = name;
    render();
  }

  function closeModal() {
    state.modal = null;
    render();
  }

  const actions = {
    'pick-serial': () => { beginSerialPick(); },
    'serial-choose': (el) => { if (bridge && bridge.serial) bridge.serial.choose(el.dataset.portId || ''); },
    'serial-cancel': () => { if (bridge && bridge.serial) bridge.serial.cancel(); },
    'connect-wifi': () => {
      const hostEl = document.getElementById('wifi-host');
      const portEl = document.getElementById('wifi-port');
      const host = hostEl ? hostEl.value : state.wifi.host;
      const port = portEl ? portEl.value : state.wifi.port;
      connectWifiTo(host, port);
    },
    'connect-ble': () => { beginBleScan(); },
    'ble-choose': (el) => { if (bridge && bridge.bluetooth) bridge.bluetooth.choose(el.dataset.id || ''); },
    'ble-cancel': () => { if (bridge && bridge.bluetooth) bridge.bluetooth.cancel(); },
    'demo': () => { connectDemo(); },
    'quick-connect': () => {
      const s = state.savedDevice;
      if (!s) return;
      if (s.kind === 'demo') connectDemo();
      else if (s.kind === 'wifi') connectWifiTo(s.host, s.port);
      else if (s.kind === 'serial') beginSerialPick();
      else if (s.kind === 'ble') beginBleScan();
    },
    'cancel-connect': () => { cancelConnect(); },
    'retry': () => { retryLast(); },
    'disconnect': () => { disconnect(); },
    'tab': (el) => { openTab(el.dataset.tab || 'dashboard'); },
    'chart-pid': (el) => {
      state.chartPid = parseInt(el.dataset.pid, 10);
      lastChartHtml = '';
      render();
    },
    'chart-window': (el) => {
      const sec = parseInt(el.dataset.sec, 10);
      if ([30, 60, 90].indexOf(sec) < 0) return;
      state.chartWindowSec = sec;
      writePref('cd_chart_window', sec);
      render();
    },
    'reset-trip': () => { resetTrip(); toast('کامپیوتر سفر صفر شد.', true); syncLive(true); },
    'read-codes': () => { readCodes(false); },
    'ask-clear': () => { openModal('confirm-clear'); },
    'confirm-clear': () => { doClearCodes(); },
    'open-log': () => { openModal('log'); },
    'open-settings': () => { openModal('settings'); },
    'close-modal': () => { closeModal(); },
    'clear-log': () => { client.clearTrafficLog(); state.trafficLog = ''; render(); toast('لاگ تشخیصی پاک شد.', true); },
    'copy-log': () => {
      const text = client.trafficLog || '';
      if (!text) { toast('لاگی برای کپی وجود ندارد.', false); return; }
      const done = () => toast('لاگ تشخیصی در کلیپ‌بورد کپی شد.', true);
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, () => fallbackCopy(text, done));
      } else fallbackCopy(text, done);
    },
    'reset-protocol': () => {
      client.clearSavedProtocol();
      toast('پروتکل ذخیره‌شده پاک شد؛ اتصال بعدی با جستجوی خودکار انجام می‌شود.', true);
      render();
    },
  };

  function fallbackCopy(text, done) {
    try {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      document.body.removeChild(ta);
      done();
    } catch (e) { toast('کپی لاگ ناموفق بود.', false); }
  }

  document.addEventListener('click', (e) => {
    const backdrop = e.target.closest ? e.target.closest('.modal-backdrop') : null;
    if (backdrop && e.target === backdrop) { closeModal(); return; }
    const el = e.target.closest ? e.target.closest('[data-action]') : null;
    if (!el) return;
    const fn = actions[el.dataset.action];
    if (!fn) return;
    e.preventDefault();
    try { fn(el, e); } catch (err) { toast((err && err.message) || 'خطای غیرمنتظره', false); }
  });

  document.addEventListener('change', (e) => {
    const t = e.target;
    if (!t) return;
    if (t.id === 'serial-baud') {
      const b = parseInt(t.value, 10);
      if ([9600, 38400, 115200].indexOf(b) >= 0) {
        state.serial.baudRate = b;
        writePref('cd_serial_baud', b);
      }
      return;
    }
    const setting = t.dataset ? t.dataset.setting : '';
    if (setting === 'chartWindow') {
      const sec = parseInt(t.value, 10);
      if ([30, 60, 90].indexOf(sec) >= 0) {
        state.chartWindowSec = sec;
        writePref('cd_chart_window', sec);
        if (state.modal === 'settings') render();
        syncLive(true);
      }
    } else if (setting === 'baud') {
      const b = parseInt(t.value, 10);
      if ([9600, 38400, 115200].indexOf(b) >= 0) {
        state.serial.baudRate = b;
        writePref('cd_serial_baud', b);
        render();
      }
    }
  });

  document.addEventListener('input', (e) => {
    const t = e.target;
    if (!t) return;
    if (t.id === 'wifi-host') state.wifi.host = t.value;
    else if (t.id === 'wifi-port') state.wifi.port = t.value;
  });

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && state.modal) { closeModal(); return; }
    if (e.key === 'Enter' && (e.target.id === 'wifi-host' || e.target.id === 'wifi-port')) {
      e.preventDefault();
      const hostEl = document.getElementById('wifi-host');
      const portEl = document.getElementById('wifi-port');
      connectWifiTo(hostEl ? hostEl.value : state.wifi.host, portEl ? portEl.value : state.wifi.port);
    }
  });

  // ---------------------------------------------------------------------------
  // Snapshot driver (only when started with PARSDIAG_SNAPSHOT=1 and ?snapshot=1)
  // ---------------------------------------------------------------------------

  function seedSnapshotHistory() {
    const now = Date.now();
    const base = Object.assign({}, state.values);
    const triples = [
      [0x0C, base[0x0C] != null ? base[0x0C] : 1820, 0.11, 0.6],
      [0x0D, base[0x0D] != null ? base[0x0D] : 64, 0.14, 0.4],
      [0x05, base[0x05] != null ? base[0x05] : 91, 0.018, 0.2],
      [0x04, base[0x04] != null ? base[0x04] : 27, 0.22, 0.9],
      [0x11, base[0x11] != null ? base[0x11] : 23, 0.2, 0.7],
      [0x0B, base[0x0B] != null ? base[0x0B] : 52, 0.10, 0.5],
      [-1, base[-1] != null ? base[-1] : 14.1, 0.012, 0.3],
    ];
    const N = 36, span = 59000;
    for (const [pid, b, amp, phase] of triples) {
      const arr = [];
      for (let i = 0; i < N; i++) {
        const u = i / (N - 1);
        const wave = Math.sin(u * Math.PI * 2.2 + phase) * 0.62
          + Math.sin(u * Math.PI * 5.4 + phase * 1.7) * 0.33
          + Math.sin(u * 11 + phase) * 0.05;
        const v = Math.max(0, b * (1 + wave * amp));
        arr.push({ t: now - span * (1 - u), v });
      }
      state.history[pid] = arr;
    }
    state.tripStart = now - 212000;
    state.trip.distanceKm = 2.6;
    state.trip.fuelLiters = 0.23;
    state.trip.movingTime = 186;
    state.lastIntegration = now;
  }

  const wait = (ms) => new Promise((r) => setTimeout(r, ms));

  async function runSnapshots() {
    if (!bridge || typeof bridge.snapshotCapture !== 'function') return;
    const shot = async (name, pre) => {
      if (pre) await pre();
      await wait(420);
      await bridge.snapshotCapture(name);
    };

    // 1) Connect screen with realistic seeded state (saved device + COM port chooser).
    resetSession();
    state.view = 'connect';
    state.modal = null;
    state.failure = null;
    state.savedDevice = { kind: 'serial', name: 'دانگل بلوتوث کلاسیک (SPP)', detail: 'پورت سریال • ۳۸۴۰۰ baud', baudRate: 38400, portName: 'COM3' };
    state.serial.baudRate = 38400;
    state.serial.picking = true;
    state.serial.ports = [
      { portId: 'COM3', portName: 'COM3', displayName: 'Standard Serial over Bluetooth link (COM3)', vendorId: '', productId: '' },
      { portId: 'COM4', portName: 'COM4', displayName: 'USB-SERIAL CH340 (COM4)', vendorId: '1A86', productId: '7523' },
    ];
    render({ top: true });
    await shot('01_connect');
    await shot('01b_connect_methods', async () => { root.scrollTo(0, document.documentElement.scrollHeight); await wait(150); });

    // 2) Connecting screen (synthetic; simulator connects too quickly to capture organically).
    state.serial.picking = false;
    state.serial.ports = [];
    state.view = 'connecting';
    state.isDemo = false;
    state.deviceName = 'دانگل بلوتوث کلاسیک (SPP)';
    state.deviceDetail = 'COM3 • ۳۸۴۰۰ baud';
    state.connectSeconds = 6;
    // Put a few realistic ELM lines into the on-screen log without touching the client.
    const fakeLog = [
      'شروع اتصال به دانگل بلوتوث کلاسیک (SPP) (COM3 • ۳۸۴۰۰ baud)',
      'در حال باز کردن کانال ارتباطی…',
      'کانال ارتباطی برقرار شد؛ شروع شناسایی دانگل.',
      '→ ATZ', '← ELM327 v2.1', 'دانگل پاسخ داد: بله',
      '→ ATI', '← ELM327 v2.1', '→ AT@1', '← OBDII v2.1',
      '→ ATSP0', '← OK', '→ 0100', '← 41 00 BE 3F A8 13',
    ];
    const origTraffic = Object.getOwnPropertyDescriptor(CD.Elm327Client.prototype, 'trafficLog');
    Object.defineProperty(client, 'trafficLog', { configurable: true, get: () => fakeLog.join('\n') });
    try {
      render({ top: true });
      await shot('02_connecting');
    } finally {
      delete client.trafficLog;
      if (origTraffic) { /* prototype descriptor remains intact */ }
    }
    state.view = 'connect';
    render({ top: true });

    // 3) Real demo connection -> dashboard & codes.
    connectDemo();
    const t0 = Date.now();
    while (Date.now() - t0 < 25000) {
      if (state.view === 'connected' && state.report && state.freezeFrame) break;
      await wait(200);
    }
    await wait(700);
    seedSnapshotHistory();
    lastChartHtml = '';
    render({ top: true });
    await wait(500);

    await shot('03_dashboard_top');
    await shot('03b_dashboard_mid', async () => { root.scrollTo(0, 620); await wait(200); });
    await shot('03c_dashboard_bottom', async () => { root.scrollTo(0, document.documentElement.scrollHeight); await wait(200); });

    // Codes tab
    state.tab = 'codes';
    render({ top: true });
    await wait(300);
    await shot('04_codes_top');
    await shot('05_codes_bottom', async () => { root.scrollTo(0, document.documentElement.scrollHeight); await wait(200); });

    // Confirm clear modal
    state.modal = 'confirm-clear';
    render();
    await shot('06_clear_confirm');
    state.modal = null;

    // Diagnostics log
    state.trafficLog = client.trafficLog;
    state.modal = 'log';
    render();
    await shot('07_diagnostics');
    state.modal = null;

    // Settings
    state.modal = 'settings';
    render();
    await shot('08_settings');
    state.modal = null;
    render();

    root.scrollTo(0, 0);
    if (typeof bridge.snapshotDone === 'function') bridge.snapshotDone();
  }

  // ---------------------------------------------------------------------------
  // Boot
  // ---------------------------------------------------------------------------

  window.addEventListener('beforeunload', () => {
    if (liveTimer) clearInterval(liveTimer);
    stopConnectTimer();
    try { client.shutdown(); } catch (e) { /* ignore */ }
  });

  ensureLiveTimer();
  render({ top: true });
  loadDtcBankWeb();

  if (SNAPSHOT) {
    // Run after first paint.
    setTimeout(() => { runSnapshots().catch((e) => console.error('snapshot failed', e)); }, 300);
  }
})(window);
