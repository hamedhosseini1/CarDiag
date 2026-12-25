'use strict';
// End-to-end UI smoke test of the ParsDiag Electron renderer, driven over the Chrome DevTools
// Protocol (no extra dependencies). Launches the real app, connects in demo mode and clicks
// through dashboard, codes, clear-codes, diagnostics, settings, disconnect and quick-connect.
//   node scripts/e2e.js

const { spawn } = require('node:child_process');
const path = require('node:path');
const http = require('node:http');
const fs = require('node:fs');

const root = path.join(__dirname, '..');
const PORT = 9333 + (process.pid % 200);
const electronPath = require('electron');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function getJson(url) {
  return new Promise((resolve, reject) => {
    http.get(url, (res) => {
      let body = '';
      res.on('data', (c) => { body += c; });
      res.on('end', () => { try { resolve(JSON.parse(body)); } catch (e) { reject(e); } });
    }).on('error', reject);
  });
}

class CDP {
  constructor(url) {
    this.ws = new WebSocket(url);
    this.id = 0;
    this.pending = new Map();
    this.exceptions = [];
    this.ready = new Promise((resolve, reject) => {
      this.ws.addEventListener('open', () => resolve());
      this.ws.addEventListener('error', (e) => reject(e));
    });
    this.ws.addEventListener('message', (ev) => {
      let msg;
      try { msg = JSON.parse(ev.data); } catch (e) { return; }
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) reject(new Error(msg.error.message)); else resolve(msg.result);
      } else if (msg.method === 'Runtime.exceptionThrown') {
        const d = msg.params.exceptionDetails;
        this.exceptions.push((d.exception && d.exception.description) || d.text);
      } else if (msg.method === 'Runtime.consoleAPICalled' && msg.params.type === 'error') {
        this.exceptions.push('console.error: ' + msg.params.args.map((a) => a.value || a.description || '').join(' '));
      }
    });
  }
  send(method, params) {
    const id = ++this.id;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params: params || {} }));
    });
  }
  async js(expression) {
    const r = await this.send('Runtime.evaluate', {
      expression: `(async () => { ${expression} })()`,
      awaitPromise: true,
      returnByValue: true,
    });
    if (r.exceptionDetails) {
      const d = r.exceptionDetails;
      throw new Error('page JS error: ' + ((d.exception && d.exception.description) || d.text));
    }
    return r.result ? r.result.value : undefined;
  }
  close() { try { this.ws.close(); } catch (e) { /* ignore */ } }
}

let passed = 0;
const failures = [];
function check(cond, label, detail) {
  if (cond) { passed += 1; console.log('  ✔ ' + label); }
  else { failures.push(label + (detail ? ' — ' + detail : '')); console.log('  ✘ ' + label + (detail ? ' — ' + detail : '')); }
}

async function waitFor(cdp, expr, timeoutMs, label) {
  const t0 = Date.now();
  for (;;) {
    const v = await cdp.js(`return (${expr});`);
    if (v) return v;
    if (Date.now() - t0 > timeoutMs) throw new Error('timeout waiting for ' + label);
    await sleep(150);
  }
}

async function main() {
  const appArg = process.env.E2E_APP || '.';
  const child = spawn(electronPath, [appArg, `--remote-debugging-port=${PORT}`], {
    cwd: root,
    env: Object.assign({}, process.env, { PARSDIAG_SNAPSHOT: '', ELECTRON_ENABLE_LOGGING: '' }),
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let appLog = '';
  child.stdout.on('data', (d) => { appLog += d; });
  child.stderr.on('data', (d) => { appLog += d; });

  let target = null;
  for (let i = 0; i < 80 && !target; i++) {
    try {
      const list = await getJson(`http://127.0.0.1:${PORT}/json/list`);
      target = (list || []).find((t) => t.type === 'page' && /index\.html/.test(t.url)) || (list || []).find((t) => t.type === 'page');
    } catch (e) { /* not up yet */ }
    if (!target) await sleep(250);
  }
  if (!target) throw new Error('DevTools target not found. Log:\n' + appLog.slice(-1500));

  const cdp = new CDP(target.webSocketDebuggerUrl);
  await cdp.ready;
  await cdp.send('Runtime.enable');
  await cdp.send('Page.enable');
  await cdp.send('Log.enable');

  try {
    // Start from a clean profile state every run and wait for the renderer to finish booting.
    await cdp.js(`localStorage.clear();`);
    await cdp.send('Page.reload');
    await sleep(700);
    await waitFor(cdp, `!!document.querySelector('.brand-title') && !!document.querySelector('[data-action="demo"]')`, 10000, 'app boot');
    console.log('— Connect screen');
    check(await cdp.js(`return !!document.querySelector('[data-action="demo"]');`), 'connect screen rendered with demo card');
    check(await cdp.js(`return document.documentElement.dir === 'rtl' && document.body.textContent.includes('اتصال به خودرو');`), 'Persian RTL layout');
    check(await cdp.js(`return document.querySelector('.brand-title').textContent === 'ParsDiag';`), 'brand title ParsDiag');
    check(await cdp.js(`const s = document.querySelector('.method-grid'); return s && s.children.length === 4;`), 'four connection methods shown (classic BT, WiFi, BLE, demo)');

    // WiFi validation (no dongle): invalid port should show an error toast and stay on connect screen.
    await cdp.js(`const p = document.getElementById('wifi-port'); p.value = 'abc'; p.dispatchEvent(new Event('input', { bubbles: true })); document.querySelector('[data-action="connect-wifi"]').click();`);
    await sleep(250);
    check(await cdp.js(`return !!document.querySelector('.toast.err') && !!document.querySelector('[data-action="demo"]');`), 'invalid WiFi port rejected with Persian error toast');

    console.log('— Demo connect + dashboard');
    await cdp.js(`document.querySelector('[data-action="demo"]').click();`);
    await waitFor(cdp, `!!document.querySelector('.connecting-card')`, 4000, 'connecting page');
    check(await cdp.js(`return document.querySelector('.connecting-card h2').textContent.includes('آماده‌سازی خودروی نمایشی');`), 'connecting page shown for demo');
    await waitFor(cdp, `!!document.querySelector('.status-card')`, 30000, 'dashboard after connect');
    check(await cdp.js(`return document.querySelector('.conn-chip').textContent.includes('حالت نمایشی');`), 'header chip says demo mode');
    check(await cdp.js(`return document.querySelectorAll('.gauge-card').length === 4;`), 'four gauges rendered');
    await waitFor(cdp, `document.querySelector('[data-gauge-value="12"]').textContent.trim() !== '—'`, 8000, 'live RPM gauge');
    check(await cdp.js(`const t = document.querySelector('[data-gauge-value="12"]').textContent; return /^[۰-۹]+$/.test(t);`), 'gauge value uses Persian digits', await cdp.js(`return document.querySelector('[data-gauge-value="12"]').textContent;`));
    check(await cdp.js(`return document.querySelector('.status-sub').textContent.includes('ISO 15765-4');`), 'protocol detected in status card');
    check(await cdp.js(`return document.querySelector('.status-sub').textContent.includes('1D4GP00R55B123456');`), 'VIN read and shown');
    await waitFor(cdp, `document.querySelectorAll('.pid-row').length > 20 && !document.querySelector('.pid-row [data-pid-value="12"]').textContent.includes('—')`, 6000, 'PID rows populated');
    const pidRows = await cdp.js(`return document.querySelectorAll('.pid-row').length;`);
    check(pidRows >= 25, 'PID catalogue rows for supported PIDs (' + pidRows + ')');
    await waitFor(cdp, `!!document.querySelector('[data-spark] svg.spark polyline')`, 10000, 'sparkline drawn');
    check(true, 'sparkline SVG rendered');
    check(await cdp.js(`const el = document.querySelector('.status-card'); return el.textContent.includes('چراغ چک موتور روشن است') && el.textContent.includes('۴') ;`), 'status hero shows MIL on and 4 codes');

    // Chart controls
    await cdp.js(`document.querySelector('[data-action="chart-pid"][data-pid="13"]').click();`);
    await sleep(200);
    check(await cdp.js(`const a = document.querySelector('.chip-btn.active'); return a && a.textContent === 'سرعت' && document.querySelector('.chart-card .chart-current').textContent.includes('km/h');`), 'chart switches to speed parameter');
    await cdp.js(`document.querySelector('[data-action="chart-window"][data-sec="30"]').click();`);
    await sleep(200);
    check(await cdp.js(`const a = document.querySelector('.seg button.active'); return a && a.dataset.sec === '30';`), 'chart window switches to 30s');
    await waitFor(cdp, `document.querySelectorAll('.chart-svg .chart-line').length === 1`, 12000, 'chart line drawn');
    check(true, 'live chart line drawn from samples');
    await cdp.js(`document.querySelector('[data-action="chart-pid"][data-pid="12"]').click(); document.querySelector('[data-action="chart-window"][data-sec="60"]').click();`);

    // Trip reset
    await cdp.js(`document.querySelector('[data-action="reset-trip"]').click();`);
    await sleep(300);
    check(await cdp.js(`return document.querySelector('[data-trip="distance"]').textContent.includes('۰٫۰');`), 'trip computer resets to zero');

    console.log('— Fault codes');
    await cdp.js(`document.querySelector('.nav-tab[data-tab="codes"]').click();`);
    await waitFor(cdp, `document.querySelectorAll('.dtc-section.stored .dtc-card').length === 3`, 8000, 'codes tab report');
    check(await cdp.js(`return [...document.querySelectorAll('.dtc-section.stored .dtc-code')].map(e=>e.textContent).join(',') === 'P0171,P0300,P0420';`), 'stored codes P0171 / P0300 / P0420');
    check(await cdp.js(`return document.querySelector('.dtc-section.pending .dtc-code').textContent === 'P0133';`), 'pending code P0133');
    check(await cdp.js(`return document.querySelector('.dtc-section.permanent .dtc-code').textContent === 'P0420';`), 'permanent code P0420');
    check(await cdp.js(`return document.querySelector('.dtc-section.stored .dtc-desc').textContent.includes('رقیق');`), 'Persian description from DTC bank');
    await waitFor(cdp, `!!document.querySelector('.freeze-card .dtc-pill')`, 5000, 'freeze frame');
    check(await cdp.js(`return document.querySelector('.freeze-card .dtc-pill').textContent === 'P0171' && document.querySelectorAll('.frame-tile').length === 7;`), 'freeze frame with 7 live values');
    check(await cdp.js(`return document.querySelector('.freeze-card').textContent.includes('۱۷۲۶') && document.querySelector('.freeze-card').textContent.includes('۶۴');`), 'freeze frame RPM/speed values');
    check(await cdp.js(`return document.querySelector('.readiness-card .ready-chips') && document.querySelector('.readiness-card .pill-red').textContent.includes('روشن');`), 'readiness monitors and MIL shown on codes tab');
    check(await cdp.js(`return [...document.querySelectorAll('.nav-tab .badge')].map(e=>e.textContent).join(',') === '۴';`), 'top tab badge shows 4 codes');

    // Clear codes: open confirm, cancel first, then confirm.
    await cdp.js(`document.querySelector('[data-action="ask-clear"]').click();`);
    await sleep(200);
    check(await cdp.js(`return !!document.querySelector('.modal-confirm') && document.body.classList.contains('modal-open');`), 'clear confirmation modal opens');
    await cdp.js(`document.querySelector('.modal-confirm [data-action="close-modal"]').click();`);
    await sleep(150);
    check(await cdp.js(`return !document.querySelector('.modal-confirm');`), 'cancel closes confirmation modal');
    await cdp.js(`document.querySelector('[data-action="ask-clear"]').click();`);
    await sleep(150);
    await cdp.js(`document.querySelector('.modal-confirm [data-action="confirm-clear"]').click();`);
    await waitFor(cdp, `!!document.querySelector('.toast.ok')`, 8000, 'clear success toast');
    await waitFor(cdp, `!!document.querySelector('.dtc-section.stored .empty-state')`, 8000, 'empty stored list after clear');
    check(await cdp.js(`return document.querySelectorAll('.dtc-section.pending .dtc-card').length === 0;`), 'pending codes also cleared');
    check(await cdp.js(`return document.querySelectorAll('.dtc-section.permanent .dtc-card').length === 1;`), 'permanent code stays after clear');
    check(await cdp.js(`return !document.querySelector('.freeze-card');`), 'freeze frame card removed after clear');
    check(await cdp.js(`return document.querySelector('.nav-tab .badge') === null;`), 'top tab badge cleared after clear');
    await waitFor(cdp, `document.querySelectorAll('.dtc-section.stored .dtc-card').length === 0 && !!document.querySelector('.dtc-section.stored .empty-state')`, 8000, 'cleared state stable');

    console.log('— Diagnostics log modal');
    await cdp.js(`document.querySelector('[data-action="open-log"]').click();`);
    await sleep(300);
    check(await cdp.js(`const pre = document.getElementById('log-pre'); return !!pre && pre.textContent.includes('→ 03') && pre.textContent.includes('41 00');`), 'diagnostics log modal shows ELM traffic');
    await cdp.js(`document.querySelector('.modal-log [data-action="close-modal"]').click();`);
    await sleep(150);
    check(await cdp.js(`return !document.querySelector('.modal-log');`), 'log modal closes');

    console.log('— Settings modal');
    await cdp.js(`document.querySelector('.icon-btn[data-action="open-settings"]').click();`);
    await sleep(200);
    check(await cdp.js(`const m = document.querySelector('.modal-settings'); return !!m && m.textContent.includes('GPL-3.0') && m.textContent.includes('۱٫۰٫۰');`), 'settings modal with about + GPL-3.0');
    await cdp.js(`const s = document.querySelector('[data-setting="chartWindow"]'); s.value = '90'; s.dispatchEvent(new Event('change', { bubbles: true }));`);
    await sleep(250);
    check(await cdp.js(`return localStorage.getItem('cd_chart_window') === '90';`), 'chart window preference persisted');
    await cdp.js(`document.querySelector('.modal-settings [data-action="close-modal"]').click();`);
    await sleep(150);
    await cdp.js(`document.querySelector('.nav-tab[data-tab="dashboard"]').click();`);
    await sleep(200);
    check(await cdp.js(`return !!document.querySelector('.seg button.active') && document.querySelector('.seg button.active').dataset.sec === '90';`), 'dashboard chart uses new 90s window');
    await cdp.js(`document.querySelector('[data-action="chart-window"][data-sec="60"]').click();`);

    // Reset saved protocol
    await cdp.js(`document.querySelector('.icon-btn[data-action="open-settings"]').click();`);
    await sleep(200);
    const protoBefore = await cdp.js(`return localStorage.getItem('cd_last_protocol');`);
    await cdp.js(`document.querySelector('[data-action="reset-protocol"]').click();`);
    await sleep(200);
    const protoAfter = await cdp.js(`return localStorage.getItem('cd_last_protocol');`);
    check(protoBefore === '6' && protoAfter === null, 'saved protocol cleared from settings', `${protoBefore} -> ${protoAfter}`);
    await cdp.js(`document.querySelector('.modal-settings [data-action="close-modal"]').click();`);

    // Keyboard Escape closes a modal
    await cdp.js(`document.querySelector('[data-action="open-log"]').click();`);
    await sleep(150);
    await cdp.js(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));`);
    await sleep(150);
    check(await cdp.js(`return !document.querySelector('.modal-log');`), 'Escape closes the modal');

    console.log('— Disconnect / quick reconnect');
    await cdp.js(`document.querySelector('[data-action="disconnect"]').click();`);
    await sleep(300);
    check(await cdp.js(`return !!document.querySelector('[data-action="demo"]') && document.querySelector('.saved-strip').textContent.includes('حالت نمایشی');`), 'disconnect returns to connect screen with saved device strip');
    await cdp.js(`document.querySelector('[data-action="quick-connect"]').click();`);
    await waitFor(cdp, `!!document.querySelector('.status-card') && !!document.querySelector('.gauge-card')`, 30000, 'quick reconnect');
    check(await cdp.js(`return document.querySelector('.conn-chip').textContent.includes('حالت نمایشی');`), 'quick connect reconnects demo');
    await waitFor(cdp, `document.querySelectorAll('.dtc-section.stored .dtc-card').length === 0 || true`, 1000, 'noop');
    await sleep(600);
    check(await cdp.js(`return document.querySelector('.nav-tab[data-tab="codes"] .badge') && document.querySelector('.nav-tab[data-tab="codes"] .badge').textContent === '۴';`), 'fresh session reloads 4 codes after reconnect');

    // Min-size window layout check
    await cdp.send('Emulation.setDeviceMetricsOverride', { width: 1040, height: 680, deviceScaleFactor: 1, mobile: false });
    await sleep(450);
    check(await cdp.js(`return document.documentElement.scrollWidth <= window.innerWidth + 1;`), 'no horizontal overflow at minimum window width (1040px)');
    const measure = await cdp.js(`const p = document.querySelector('.page'); return { w: Math.round(p.getBoundingClientRect().width), doc: document.documentElement.scrollWidth, win: window.innerWidth, gauges: getComputedStyle(document.querySelector('.gauge-grid')).gridTemplateColumns.split(' ').length };`);
    check(measure.gauges === 2, 'gauges reflow to two columns at 1040px', JSON.stringify(measure));
    console.log('  min-size layout:', JSON.stringify(measure));
    // Capture a min-size screenshot for visual review.
    try {
      const shot = await cdp.send('Page.captureScreenshot', { format: 'png' });
      fs.writeFileSync(path.join(root, 'screenshots', '09_dashboard_min_width.png'), Buffer.from(shot.data, 'base64'));
      console.log('  saved screenshots/09_dashboard_min_width.png');
    } catch (e) { console.log('  (min-size screenshot skipped: ' + e.message + ')'); }
    await cdp.send('Emulation.clearDeviceMetricsOverride');

    await sleep(250);
    check(cdp.exceptions.length === 0, 'no uncaught renderer exceptions', cdp.exceptions.slice(0, 3).join(' | '));
  } finally {
    cdp.close();
    try { child.kill('SIGTERM'); } catch (e) { /* ignore */ }
    await sleep(300);
    try { child.kill('SIGKILL'); } catch (e) { /* ignore */ }
  }

  console.log(`\nE2E result: ${passed} passed, ${failures.length} failed`);
  if (failures.length) {
    for (const f of failures) console.log('  FAIL: ' + f);
    process.exit(1);
  }
}

main().catch((err) => {
  console.error('E2E runner error:', err && err.stack ? err.stack : err);
  process.exit(2);
});
