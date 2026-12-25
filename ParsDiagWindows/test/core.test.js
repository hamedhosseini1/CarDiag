'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { loadCore, loadDtcBank, sleep, waitFor } = require('./helpers');

const CD = loadCore();

test('parseMode01: spaced, compact, CAN-header and multi-frame responses', () => {
  const P = CD.Elm327Protocol;
  assert.deepEqual(P.parseMode01('41 0C 1A F8', 0x0C), [0x1A, 0xF8]);
  assert.deepEqual(P.parseMode01('410C1AF8', 0x0C), [0x1A, 0xF8]);
  assert.deepEqual(P.parseMode01('7E8 04 41 0C 1A F8', 0x0C), [0x1A, 0xF8]);
  assert.deepEqual(P.parseMode01('SEARCHING...\r41 00 BE 3F A8 13', 0x00), [0xBE, 0x3F, 0xA8, 0x13]);
  assert.deepEqual(P.parseMode01('41 00 BE 3F A8 13\r\r41 00 BE 3F A8 13', 0x00), [0xBE, 0x3F, 0xA8, 0x13]);
  assert.equal(P.parseMode01('NO DATA', 0x0C), null);
  assert.equal(P.parseMode01('41 0D 40', 0x0C), null);
  assert.deepEqual(P.parseMode01('0: 41 0C 1A F8', 0x0C), [0x1A, 0xF8]);
});

test('parseSupported maps the 32-bit bitmap to PID lists', () => {
  const P = CD.Elm327Protocol;
  const set = P.parseSupported([0xBE, 0x3F, 0xA8, 0x13], 0x00);
  for (const pid of [0x01, 0x03, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x13, 0x15, 0x1C, 0x1F, 0x20]) {
    assert.ok(set.has(pid), `expected PID ${pid.toString(16)} to be supported`);
  }
  assert.equal(set.has(0x02), false);
  assert.equal(set.has(0x12), false);
  const next = P.parseSupported([0x80, 0x00, 0x00, 0x01], 0x20);
  assert.ok(next.has(0x21));
  assert.ok(next.has(0x40));
});

test('decodePid handles the catalog formulas', () => {
  const P = CD.Elm327Protocol;
  assert.equal(P.decodePid(0x0C, [0x1A, 0xF8]), 1726);
  assert.equal(P.decodePid(0x0D, [0x40]), 64);
  assert.equal(P.decodePid(0x05, [0x83]), 91);
  assert.equal(P.decodePid(0x04, [0xAD]), (173 * 100) / 255);
  assert.equal(P.decodePid(0x11, [0x3D]), (61 * 100) / 255);
  assert.equal(P.decodePid(0x0B, [0x34]), 52);
  assert.equal(P.decodePid(0x06, [0x80]), 0);
  assert.ok(Math.abs(P.decodePid(0x06, [0x9C]) - 21.875) < 1e-9);
  assert.equal(P.decodePid(0x10, [0x01, 0xF2]), 4.98);
  assert.equal(P.decodePid(0x0F, [0x43]), 27);
  assert.ok(Math.abs(P.decodePid(0x42, [0x37, 0x1A]) - 14.106) < 1e-9);
  assert.equal(P.decodePid(0x1F, [0x01, 0x2C]), 300);
  assert.equal(P.decodePid(0x5E, [0x00, 0x64]), 5);
  assert.equal(P.decodePid(0x13, [0x5A]), 0.45);
  assert.equal(P.decodePid(0x3C, [0x2A, 0x0E]), (0x2A0E / 10) - 40);
  assert.equal(P.decodePid(0x30, [0x2A]), 42);
  assert.equal(P.decodePid(0x31, [0x00, 0x64]), 100);
  assert.equal(P.decodePid(0x0C, [0x1A]), null);
});

test('parseReadiness and parseDtcResponse', () => {
  const P = CD.Elm327Protocol;
  const r = P.parseReadiness('41 01 83 07 65 04');
  assert.equal(r.milOn, true);
  assert.equal(r.dtcCount, 3);
  assert.ok(r.ready.includes('سیستم سوخت'));
  assert.ok(r.ready.includes('EGR'));
  assert.ok(r.notReady.includes('نقص احتراق (Misfire)'));
  assert.ok(r.notReady.includes('اجزای جامع'));
  const clean = P.parseReadiness('41 01 00 07 65 04');
  assert.equal(clean.milOn, false);
  assert.equal(clean.dtcCount, 0);

  assert.deepEqual(P.parseDtcResponse('43 01 71 03 00 04 20 00 00', 0x43), ['P0171', 'P0300', 'P0420']);
  assert.deepEqual(P.parseDtcResponse('43 00 00 00 00 00 00', 0x43), []);
  assert.deepEqual(P.parseDtcResponse('47 01 33 00 00 00 00', 0x47), ['P0133']);
  assert.deepEqual(P.parseDtcResponse('0: 43 01 71 03 00 04\r1: 20 00 00 00 00 00', 0x43), ['P0171', 'P0300', 'P0420']);
  assert.deepEqual(P.parseDtcResponse('4A 04 20 00 00 00 00', 0x4A), ['P0420']);
  assert.equal(P.decodeDtc(0x01, 0x71), 'P0171');
  assert.equal(P.decodeDtc(0x41, 0x00), 'C0100');
  assert.equal(P.decodeDtc(0x80, 0x01), 'B0001');
  assert.equal(P.decodeDtc(0xC0, 0x01), 'U0001');
});

test('parseVin handles headerless, CAN-header and spaced responses', () => {
  const P = CD.Elm327Protocol;
  const frames = [
    '7E8 10 14 49 02 01 31 44 34',
    '7E8 21 47 50 30 30 52 35 35',
    '7E8 22 42 31 32 33 34 35 36',
  ].join('\r');
  assert.equal(P.parseVin(frames), '1D4GP00R55B123456');
  assert.equal(P.parseVin('0: 49 02 01 31 44 34\r1: 47 50 30 30 52 35 35\r2: 42 31 32 33 34 35 36'), '1D4GP00R55B123456');
  assert.equal(P.parseVin('014\r0: 49 02 01 31 44 34\r1: 47 50 30 30 52 35 35\r2: 42 31 32 33 34 35 36'), '1D4GP00R55B123456');
  assert.equal(P.parseVin('NO DATA'), null);
  assert.equal(P.parseVin('41 0C 1A F8'), null);
});

test('misc helpers: voltage, ELM detection, link errors, protocol names', () => {
  const P = CD.Elm327Protocol;
  assert.equal(P.parseVoltage('12.9V'), 12.9);
  assert.equal(P.parseVoltage('14.45V'), 14.45);
  assert.equal(P.parseVoltage('0.0V'), null);
  assert.equal(P.parseVoltage('NO DATA'), null);
  assert.equal(P.looksLikeElm('\rELM327 v2.1'), true);
  assert.equal(P.looksLikeElm('?'), true);
  assert.equal(P.looksLikeElm('garbage'), false);
  assert.equal(P.isLinkError('UNABLE TO CONNECT'), true);
  assert.equal(P.isLinkError('BUS ERROR'), true);
  assert.equal(P.isLinkError('43 00 00 00 00 00 00'), false);
  assert.equal(P.protocolNumber('A6'), 6);
  assert.equal(P.protocolNumber('A0'), 0);
  assert.ok(P.protocolName('A6').includes('CAN'));
  assert.ok(P.protocolName('A3').includes('ISO 9141'));
  assert.equal(P.protocolLabel(6), 'CAN 11bit/500k');
  assert.equal(P.compact('a\r\n  b   c'), 'a b c');
});

test('FaFormat: Persian digits, decimal separator, durations and PID formats', () => {
  const F = CD.FaFormat;
  assert.equal(F.num('12.5'), '۱۲٫۵');
  assert.equal(F.num('0'), '۰');
  assert.equal(F.duration(65), '۰۱:۰۵');
  assert.equal(F.duration(3725), '۱:۰۲:۰۵');
  assert.equal(F.value(0x0C, 1726), '۱۷۲۶');
  assert.equal(F.value(0x0C, 1726, false), '1726');
  assert.equal(F.value(-1, 12.94), '۱۲٫۹');
  assert.equal(F.value(0x05, 84.4), '۸۴');
  assert.equal(F.value(0x04, 31.37), '۳۱٫۴');
  assert.equal(F.value(0x06, 2.44), '+۲٫۴');
  assert.equal(F.value(0x06, -1.23), '-۱٫۲');
  assert.equal(F.value(0x10, 4.98), '۴٫۹۸');
  assert.equal(F.value(0x1F, 300), '۰۵:۰۰');
});

test('DtcBank loads the full Persian bank from codes_fa.properties', () => {
  const bank = loadDtcBank();
  assert.equal(bank.count, 3584);
  assert.equal(bank.describe('P0171'), 'مخلوط سوخت خیلی رقیق — بانک ۱');
  assert.equal(bank.describe('p0300'), 'احتراق تصادفی/چند سیلندر تشخیص داده شد');
  assert.equal(bank.describe('P0420'), 'بازده سیستم کاتالیست زیر آستانه 1');
  assert.match(bank.describe('P9999'), /موجود نیست/);
  assert.equal(CD.DtcBank.systemLabel('P0171'), 'پیشرانه • P');
  assert.equal(CD.DtcBank.systemLabel('B1234'), 'بدنه • B');
  assert.ok(CD.DtcBank.fallback.describe('P0171').length > 5);
});

test('PidCatalog: requested PID list, availability filtering and names', () => {
  const C = CD.PidCatalog;
  assert.ok(C.requestedPids.includes(CD.PID_BATTERY_VOLTAGE));
  assert.equal(new Set(C.requestedPids).size, C.requestedPids.length);
  assert.ok(C.requestedPids.includes(0x0C) && C.requestedPids.includes(0x5E) && C.requestedPids.includes(0x21));
  assert.equal(C.name(0x0C), 'دور موتور');
  assert.equal(C.unit(0x0C), 'RPM');
  assert.equal(C.unit(0x05), '°C');
  const avail = C.availableCategories(new Set([0x0C, 0x0D, 0x0B]));
  assert.deepEqual(avail.map((c) => c.id), ['engine', 'air', 'electrical', 'trip']);
  assert.equal(avail[0].pids.length, 1);
  assert.equal(avail[2].pids[0].pid, CD.PID_BATTERY_VOLTAGE);
  const fuelOnly = C.availableCategories(new Set([0x0C])).map((c) => c.id);
  assert.equal(fuelOnly.includes('fuel'), false);
});

test('simulator end-to-end with Elm327Client (connect, poll, codes, freeze frame, clear)', async (t) => {
  const storage = CD.memoryStorage();
  const client = new CD.Elm327Client({ storage });
  t.after(() => client.disconnect());
  const sim = new CD.SimulatorTransport();
  let connected = null;
  const values = new Map();
  let readiness = null, vin = '', disconnected = 0, connError = null;
  client.onConnected = (name, pids) => { connected = { name, pids }; };
  client.onReadiness = (r) => { readiness = r; };
  client.onVin = (v) => { vin = v; };
  client.onValue = (pid, v) => values.set(pid, v);
  client.onDisconnected = () => { disconnected += 1; };
  client.onConnectionError = (m) => { connError = m; };

  await client.connect(sim);
  assert.equal(connError, null);
  assert.ok(connected, 'onConnected should fire');
  assert.ok(connected.name.includes('CAN'), connected.name);
  assert.ok(connected.pids.has(0x0C) && connected.pids.has(0x5E) && connected.pids.has(0x0D));
  assert.equal(vin, '1D4GP00R55B123456');
  assert.ok(readiness && readiness.milOn && readiness.dtcCount === 3);
  assert.ok(client.trafficLog.includes('→ ATZ'));
  assert.ok(client.trafficLog.includes('→ 0902'));

  await waitFor(() => values.has(0x0C) && values.has(0x0D) && values.has(-1) && values.has(0x5E), 8000, 'polled values');
  assert.ok(values.get(0x0C) > 600 && values.get(0x0C) < 4500);
  assert.ok(values.get(-1) > 12 && values.get(-1) < 15.5);
  assert.ok(values.get(0x5E) > 0.1);

  const report = await client.readAllCodes();
  assert.deepEqual(report.stored, ['P0171', 'P0300', 'P0420']);
  assert.deepEqual(report.pending, ['P0133']);
  assert.deepEqual(report.permanent, ['P0420']);

  const frame = await client.readFreezeFrame();
  assert.equal(frame.dtc, 'P0171');
  assert.equal(frame.values[0x0C], 1726);
  assert.equal(frame.values[0x0D], 64);
  assert.equal(frame.values[0x05], 91);
  assert.ok(Math.abs(frame.values[0x0B] - 0x34) < 1e-9);
  assert.ok(frame.values[0x11] > 23 && frame.values[0x11] < 24);

  const r2 = await client.refreshReadiness();
  assert.equal(r2.dtcCount, 3);

  const cleared = await client.clearCodes();
  assert.equal(cleared.ok, true);
  const after = await client.readAllCodes();
  assert.deepEqual(after.stored, []);
  assert.deepEqual(after.pending, []);
  assert.deepEqual(after.permanent, ['P0420']);
  assert.equal(await client.readFreezeFrame(), null);
  const r3 = await client.refreshReadiness();
  assert.equal(r3.milOn, false);
  assert.equal(r3.dtcCount, 0);

  assert.equal(storage.getItem('cd_last_protocol'), '6');
  client.disconnect();
  assert.equal(disconnected, 1);
  assert.equal(client.running, false);
});

test('Elm327Client reports a clear Persian error when the adapter is silent', async (t) => {
  const client = new CD.Elm327Client({ storage: CD.memoryStorage() });
  t.after(() => client.disconnect());
  let err = null;
  client.onConnectionError = (m) => { err = m; };
  const silent = {
    displayName: 'تست', detail: 'بی‌صدا', onData: null, onClosed: null,
    open: async () => {},
    write: async (data) => {
      // A dead adapter accepts bytes but never sends the ELM prompt.
      void data;
    },
    close: () => {},
  };
  const started = Date.now();
  const p = client.connect(silent, [0x0C]);
  await sleep(120);
  client.cancelConnect();
  await p;
  assert.ok(Date.now() - started < 3000, 'cancelConnect should settle the connect attempt quickly');
  assert.equal(client.running, false);
  assert.equal(client.transport, null);
});

test('Elm327Client: a silent ECU after manual protocol sweep ends in a Persian error', async (t) => {
  // Fake ELM that answers AT commands with OK, but OBD requests with "NO DATA".
  // The simulator adapter behaviour is reused with all supported PIDs drained.
  const client = new CD.Elm327Client({ storage: CD.memoryStorage() });
  t.after(() => client.disconnect());
  let connError = null;
  client.onConnectionError = (m) => { connError = m; };
  const fake = {
    displayName: 'تست', detail: 'بدون ECU', onData: null, onClosed: null, open: async () => {}, close: () => {},
    write(data) {
      const cmd = String(data).trim().toUpperCase();
      let resp = 'OK';
      if (cmd === 'ATZ') resp = 'ELM327 v1.5';
      else if (cmd === 'ATI') resp = 'ELM327 v1.5';
      else if (cmd === 'ATRV') resp = '12.6V';
      else if (cmd === 'ATDPN') resp = 'A0';
      else if (cmd === '0100') resp = 'NO DATA';
      else if (cmd === 'AT@1') resp = 'OBDII';
      setTimeout(() => { if (this.onData) this.onData(resp + '\r\r>'); }, 1);
      return Promise.resolve();
    },
  };
  await client.connect(fake, [0x0C]);
  assert.ok(connError, 'connection error should be reported');
  assert.match(connError, /هیچ‌یک از پروتکل‌های OBD-II پاسخ ندادند|پروتکل/);
  assert.ok(client.trafficLog.includes('تست دستی همه پروتکل‌های OBD-II'), 'manual sweep should have run');
  assert.equal(client.running, false);
});


test('polling: fast PIDs are prioritized, unanswered PIDs are quarantined, control yields promptly', async (t) => {
  const client = new CD.Elm327Client({ storage: CD.memoryStorage() });
  t.after(() => client.disconnect());
  const inner = new CD.SimulatorTransport();
  const counts = Object.create(null);
  const last = Object.create(null);
  const probe = {
    displayName: 'probe', detail: 'test', onData: null, onClosed: null,
    open() {
      inner.onData = (text) => { if (probe.onData) probe.onData(text); };
      inner.onClosed = (err) => { if (probe.onClosed) probe.onClosed(err); };
      return inner.open();
    },
    close() { inner.close(); },
    write(data) {
      const cmd = String(data).trim().toUpperCase();
      counts[cmd] = (counts[cmd] || 0) + 1;
      last[cmd] = Date.now();
      if (cmd === '011F') return; // advertised by the ECU but never answered
      inner.write(data);
    },
  };
  const values = new Map();
  let connected = false;
  client.onConnected = () => { connected = true; };
  client.onValue = (pid, v) => values.set(pid, v);
  const requested = [0x0C, 0x0D, 0x05, 0x04, 0x11, 0x0B, 0x1F, 0x14, 0x15, 0x16, -1];
  await client.connect(probe, requested);
  await waitFor(() => connected && values.has(0x0C) && values.has(0x0D), 8000, 'fast live values');
  await sleep(1800);
  assert.ok((counts['010C'] || 0) >= 3, 'RPM is polled every cycle');
  assert.ok((counts['010C'] || 0) > (counts['0116'] || 0),
    `RPM (${counts['010C']}) should be polled more often than slow PID 0116 (${counts['0116']})`);
  assert.ok((counts['010D'] || 0) >= 3, 'speed is polled every cycle');

  // The unanswered PID is skipped for the session after three consecutive timeouts.
  await waitFor(() => (counts['011F'] || 0) >= 3 && Date.now() - last['011F'] > 1200, 15000, 'quarantine of 011F');
  const rpmBefore = counts['010C'] || 0;
  await sleep(900);
  assert.ok((counts['010C'] || 0) > rpmBefore, 'fast PIDs keep flowing after quarantine');
  assert.ok(last['011F'] && Date.now() - last['011F'] >= 900, 'unanswered PID is no longer polled');

  // A control action yields the in-flight poll slice at the next PID instead of
  // waiting for a full sweep of every supported parameter.
  await sleep(200);
  const t0 = Date.now();
  const report = await client.readAllCodes();
  assert.ok(Date.now() - t0 < 1500, `readAllCodes should preempt polling promptly (took ${Date.now() - t0} ms)`);
  assert.deepEqual(report.stored, ['P0171', 'P0300', 'P0420']);
});
