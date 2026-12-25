(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});
  const DEFAULTS_KEY = 'cd_last_protocol';
  const MAX_LOG_LINES = 400;
  const VIN_RX = /^[A-HJ-NPR-Z0-9]{17}$/;
  const BATTERY = -1;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

  function elmError(message, friendly) {
    const e = new Error(message);
    if (friendly) e.friendly = true;
    return e;
  }

  /// ELM327 session: adapter initialisation, protocol discovery, PID polling, DTC read/clear
  /// and freeze-frame reading. A JS port of the ParsDiag Swift/Android `Elm327Client`.
  class Elm327Client {
    constructor(opts) {
      opts = opts || {};
      this.storage = opts.storage || memoryStorage();
      // Callbacks (always invoked from async continuations of this client)
      this.onConnected = null;
      this.onReadiness = null;
      this.onVin = null;
      this.onValue = null;
      this.onDisconnected = null;
      this.onConnectionError = null;

      this.ioTail = Promise.resolve();
      this.transport = null;
      this.running = false;
      // Number of active control operations (codes / readiness / freeze frame).
      // Polling pauses while it is above zero; it is incremented synchronously
      // when a control action is requested so an in-flight poll slice yields
      // before the next PID instead of delaying the control command behind a
      // whole sweep.
      this.controlDepth = 0;
      this.pollingBusy = false;
      this.connectToken = 0;
      this.buffer = '';
      this.rxWaiter = null;
      this.readerActive = false;
      this.pollTimer = null;
      this.activePids = [];
      this.fastLane = [];
      this.rotationLane = [];
      this.slowLane = [];
      this.rotationIndex = 0;
      this.slowIndex = 0;
      this.misses = new Map();
      this.quarantined = new Set();
      this.logLines = [];
      const saved = parseInt(this.storage.getItem(DEFAULTS_KEY) || '0', 10);
      this.lastWorkingProtocol = isFinite(saved) ? saved : 0;
    }

    get trafficLog() { return this.logLines.join('\n'); }

    get paused() { return this.controlDepth > 0; }

    _beginControl() { this.controlDepth += 1; }

    _endControl() { this.controlDepth = Math.max(0, this.controlDepth - 1); }

    clearTrafficLog() { this.logLines = []; }

    addLog(line) {
      this.logLines.push(line);
      if (this.logLines.length > MAX_LOG_LINES) this.logLines.splice(0, this.logLines.length - MAX_LOG_LINES);
    }

    clearSavedProtocol() {
      this.lastWorkingProtocol = 0;
      try { this.storage.removeItem(DEFAULTS_KEY); } catch (e) { /* ignore */ }
    }

    _enqueue(fn) {
      const run = this.ioTail.then(fn, fn);
      this.ioTail = run.then(() => {}, () => {});
      return run;
    }

    _isCurrent(token) { return token === this.connectToken; }

    // MARK: - Connect

    connect(transport, requestedPids) {
      const token = ++this.connectToken;
      const requested = requestedPids || CD.PidCatalog.requestedPids;
      this.clearTrafficLog();
      this.addLog(`شروع اتصال به ${transport.displayName} (${transport.detail})`);
      return this._enqueue(() => this._doConnect(transport, requested, token));
    }

    cancelConnect() {
      this.connectToken += 1;
      this.running = false;
      this.controlDepth = 0;
      this._stopPolling();
      this.closeTransport();
    }

    async _doConnect(transport, requested, token) {
      try {
        if (!this._isCurrent(token)) return;
        this.closeTransport();
        this.running = false;
        this.controlDepth = 0;
        this.activePids = [];

        this.addLog('در حال باز کردن کانال ارتباطی…');
        transport.onData = (text) => this._handleIncoming(text);
        transport.onClosed = () => this._transportClosed();
        let openTimer = null;
        const timeoutPromise = new Promise((_, reject) => {
          openTimer = setTimeout(() => reject(elmError('اتصال به دانگل برقرار نشد.')), 20000);
        });
        try {
          await Promise.race([Promise.resolve().then(() => transport.open()), timeoutPromise]);
          clearTimeout(openTimer);
        } catch (e) {
          clearTimeout(openTimer);
          throw e;
        }
        if (!this._isCurrent(token)) {
          transport.onData = null;
          transport.onClosed = null;
          try { transport.close(); } catch (e) { /* ignore */ }
          return;
        }
        this.transport = transport;
        this.buffer = '';
        this.readerActive = true;
        this.addLog('کانال ارتباطی برقرار شد؛ شروع شناسایی دانگل.');

        // Initialise ELM327
        let atz = await this._safeCommand('ATZ', 4500);
        if (!CD.Elm327Protocol.looksLikeElm(atz)) {
          await sleep(350);
          atz = await this._safeCommand('ATZ', 6000);
        }
        if (!this._isCurrent(token)) { this.closeTransport(); return; }
        const ati = await this._safeCommand('ATI', 1500);
        const adapterResponded = CD.Elm327Protocol.looksLikeElm(atz) || CD.Elm327Protocol.looksLikeElm(ati);
        this.addLog('دانگل پاسخ داد: ' + (adapterResponded ? 'بله' : 'خیر'));
        if (!adapterResponded) this.addLog(`ATZ: ${atz.trim()} | ATI: ${ati.trim()}`);
        await this._safeCommand('ATE0', 1200);
        await this._safeCommand('ATL0', 800);
        await this._safeCommand('ATS1', 800);
        await this._safeCommand('ATH0', 800);
        const atDesc = await this._safeCommand('AT@1', 1200);
        this.addLog('شناسه دانگل (AT@1): ' + atDesc.trim());
        await this._safeCommand('ATAT1', 600);
        await this._safeCommand('ATST64', 600);
        const voltage = await this._safeCommand('ATRV', 1200);
        this.addLog('ولتاژ پریز OBD (ATRV): ' + voltage.trim());

        const supported = new Set();
        let pid00 = null;
        const saved = this.lastWorkingProtocol;
        if (saved > 0) {
          this.addLog(`پروتکل موفق قبلی: ${saved} (${CD.Elm327Protocol.protocolLabel(saved)})`);
          await this._safeCommand('ATSP' + saved, 1200);
          if (saved === 3 || saved === 4 || saved === 5) await this._safeCommand('ATKW0', 600);
          pid00 = CD.Elm327Protocol.parseMode01(await this._safeCommand('0100', 9000), 0x00);
          if (pid00) this.addLog('اتصال با همان پروتکل قبلی برقرار شد.');
        }
        if (!pid00) {
          await this._safeCommand('ATSP0', 1500);
          const autoResponse = await this._safeCommand('0100', 15000);
          pid00 = CD.Elm327Protocol.parseMode01(autoResponse, 0x00);
          if (!pid00) {
            const up = autoResponse.toUpperCase();
            this.addLog('جستجوی خودکار پروتکل ناموفق بود'
              + (up.includes('UNABLE TO CONNECT') ? ' (UNABLE TO CONNECT)' : '')
              + '؛ شروع تلاش دستی روی پروتکل‌های OBD-II…');
            pid00 = await this._tryManualProtocols(token);
          }
        }
        if (!this._isCurrent(token)) { this.closeTransport(); return; }
        if (!pid00) {
          const dpn = await this._safeCommand('ATDPN', 1200);
          this.addLog('پروتکل انتخاب‌شده (ATDPN): ' + dpn.trim());
          this.addLog(adapterResponded
            ? 'دانگل پاسخ می‌دهد اما ECU خودرو به هیچ پروتکل OBD-II پاسخ نداد.'
            : 'دانگل به دستورات AT پاسخ نداد.');
          throw elmError(adapterResponded ? 'no_ecu' : 'no_adapter');
        }
        for (const p of CD.Elm327Protocol.parseSupported(pid00, 0x00)) supported.add(p);

        if (supported.has(0x20)) {
          const d = await this._queryMode01Raw(0x20, 4000);
          if (d) for (const p of CD.Elm327Protocol.parseSupported(d, 0x20)) supported.add(p);
        }
        if (supported.has(0x40)) {
          const d = await this._queryMode01Raw(0x40, 4000);
          if (d) for (const p of CD.Elm327Protocol.parseSupported(d, 0x40)) supported.add(p);
        }

        const dpn = await this._safeCommand('ATDPN', 1200);
        const protocolName = CD.Elm327Protocol.protocolName(dpn);
        const protocolNumber = CD.Elm327Protocol.protocolNumber(dpn);
        if (protocolNumber > 0) {
          this.lastWorkingProtocol = protocolNumber;
          try { this.storage.setItem(DEFAULTS_KEY, String(protocolNumber)); } catch (e) { /* ignore */ }
        }
        this.addLog(`پروتکل خودرو: ${protocolName} | تعداد PID پشتیبانی‌شده: ${supported.size}`);

        this.activePids = requested.filter((p) => p === BATTERY || supported.has(p));
        if (!this._isCurrent(token)) { this.closeTransport(); return; }
        this.running = true;
        if (this.onConnected) this.onConnected(protocolName, supported);

        // Emission readiness monitors + MIL status (mode 01 PID 01)
        const readiness = CD.Elm327Protocol.parseReadiness(await this._safeCommand('0101', 3000));
        if (readiness && this._isCurrent(token) && this.onReadiness) this.onReadiness(readiness);

        // VIN is optional; read with headers enabled then restore headers off
        const vin = await this._readVin();
        if (vin && this._isCurrent(token) && this.onVin) this.onVin(vin);
        if (!this._isCurrent(token)) { this.closeTransport(); return; }

        if (this.running) this._startPolling(token);
      } catch (err) {
        if (!this._isCurrent(token)) return;
        this.running = false;
        this.closeTransport();
        const msg = this._friendlyError(err);
        this.addLog(`خطای اتصال: ${msg} [${(err && err.message) ? err.message : err}]`);
        if (this.onConnectionError) this.onConnectionError(msg);
      }
    }

    // MARK: - Manual protocol sweep

    async _tryManualProtocols(token) {
      this.addLog('— تست دستی همه پروتکل‌های OBD-II —');
      await this._safeCommand('ATD', 1500);
      await this._safeCommand('ATE0', 800);
      await this._safeCommand('ATL0', 600);
      await this._safeCommand('ATS1', 600);
      await this._safeCommand('ATH0', 600);
      await this._safeCommand('ATAT1', 600);
      await this._safeCommand('ATST64', 600);

      // CAN first (fast and most common), then KWP, ISO 9141, J1850.
      for (const p of [6, 7, 8, 9, 5, 3, 4, 1, 2]) {
        if (!this._isCurrent(token)) return null;
        const data = await this._probeProtocol(p);
        if (data) {
          this.addLog(`پروتکل ${p} (${CD.Elm327Protocol.protocolLabel(p)}) پاسخ داد؛ با همین پروتکل ادامه می‌دهیم.`);
          this.lastWorkingProtocol = p;
          return data;
        }
      }
      this.addLog('هیچ‌کدام از پروتکل‌های OBD-II پاسخ ندادند.');
      this.addLog('تلاش نهایی با جستجوی خودکار و تایمینگ کندتر…');
      await this._safeCommand('ATAT2', 600);
      await this._safeCommand('ATST96', 600);
      await this._safeCommand('ATSP0', 1500);
      const data = CD.Elm327Protocol.parseMode01(await this._safeCommand('0100', 22000), 0x00);
      if (data) this.addLog('جستجوی خودکار در تلاش دوم موفق شد.');
      return data;
    }

    async _probeProtocol(p) {
      const kline = (p === 3 || p === 4 || p === 5);
      const sp = await this._safeCommand('ATSP' + p, 1500);
      if (sp.includes('?')) {
        this.addLog(`پروتکل ${p} (${CD.Elm327Protocol.protocolLabel(p)}): این دانگل پشتیبانی نمی‌کند`);
        return null;
      }
      if (kline) {
        // Many non-US ECUs use non-standard keyword bytes; without ATKW0 the ELM rejects the handshake.
        await this._safeCommand('ATKW0', 600);
        await this._safeCommand('ATSW00', 600);
        await this._safeCommand('ATST64', 600);
      }
      let data = await this._request0100(kline ? 6000 : 3500);
      if (data) return data;
      if (p === 3) {
        await this._safeCommand('ATIB10', 600);
        data = await this._request0100(6000);
        if (data) { this.addLog('ISO 9141 با آدرس init 0x10 پاسخ داد.'); return data; }
        await this._logInitHandshake('ATSI', 'ISO 9141 / آدرس 0x10');
        data = await this._request0100(6000);
        if (data) { this.addLog('ISO 9141 پس از init دستی پاسخ داد.'); return data; }
      } else if (p === 4) {
        await this._safeCommand('ATIIA10', 600);
        data = await this._request0100(6000);
        if (data) { this.addLog('KWP 5-baud با آدرس init 0x10 پاسخ داد.'); return data; }
        await this._logInitHandshake('ATSI', 'KWP 5-baud / آدرس 0x10');
        data = await this._request0100(6000);
        if (data) { this.addLog('KWP 5-baud پس از init دستی پاسخ داد.'); return data; }
      } else if (p === 5) {
        await this._logInitHandshake('ATFI', 'KWP fast');
        data = await this._request0100(6000);
        if (data) { this.addLog('KWP سریع پس از init دستی پاسخ داد.'); return data; }
      }
      return null;
    }

    async _logInitHandshake(cmd, label) {
      await this._safeCommand('ATH1', 600);
      const resp = await this._safeCommand(cmd, 3000);
      const text = CD.Elm327Protocol.compact(resp);
      this.addLog(`init ${label}: ` + (text || '(بدون پاسخ)'));
      await this._safeCommand('ATH0', 600);
    }

    async _request0100(timeoutMs) {
      const resp = await this._safeCommand('0100', timeoutMs);
      const data = CD.Elm327Protocol.parseMode01(resp, 0x00);
      if (data) return data;
      // On slow K-line ECUs the first request after the handshake is often swallowed.
      const up = resp.toUpperCase();
      const retry = (up.includes('BUS INIT') || up.includes('SEARCHING') || up.trim() === '')
        && !up.includes('UNABLE TO CONNECT');
      if (retry) return CD.Elm327Protocol.parseMode01(await this._safeCommand('0100', timeoutMs), 0x00);
      return null;
    }

    async _readVin() {
      await this._safeCommand('ATH1', 600);
      const resp = await this._safeCommand('0902', 5000);
      await this._safeCommand('ATH0', 600);
      const vin = CD.Elm327Protocol.parseVin(resp);
      if (vin && VIN_RX.test(vin)) return vin;
      return null;
    }

    // MARK: - Polling

    /// Splits the supported PIDs into priority lanes so the adapter is never
    /// asked for all ~45 parameters in one blocking sweep:
    ///  - fast lane: RPM and speed, refreshed every cycle
    ///  - rotation lane: coolant, load, throttle, MAP and battery, one per cycle
    ///  - slow lane: everything else, two per cycle round-robin
    /// A PID that fails to answer three times in a row is quarantined for the
    /// rest of the session so one unsupported PID cannot stall every cycle.
    _configurePollLanes() {
      const fast = [0x0C, 0x0D];
      const rotate = [0x05, 0x04, 0x11, 0x0B, BATTERY];
      const active = new Set(this.activePids);
      this.fastLane = fast.filter((p) => active.has(p));
      this.rotationLane = rotate.filter((p) => active.has(p));
      this.slowLane = this.activePids.filter((p) => !fast.includes(p) && !rotate.includes(p));
      this.rotationIndex = 0;
      this.slowIndex = 0;
      this.misses = new Map();
      this.quarantined = new Set();
    }

    _startPolling(token) {
      this._stopPolling();
      this._configurePollLanes();
      this.pollTimer = setInterval(() => {
        if (!this.running || this.controlDepth > 0 || this.pollingBusy || !this._isCurrent(token)) return;
        this.pollingBusy = true;
        this._enqueue(async () => {
          try {
            await this._pollCycle(token);
          } finally {
            this.pollingBusy = false;
          }
        });
      }, 40);
    }

    async _pollCycle(token) {
      const canPoll = () => this.running && this.controlDepth === 0 && this._isCurrent(token);
      for (const pid of this.fastLane) {
        if (!canPoll()) return;
        if (!this.quarantined.has(pid)) await this._pollOne(pid, token);
      }
      if (!canPoll()) return;
      const rotated = this._takeNext(this.rotationLane, 'rotationIndex');
      if (rotated != null) await this._pollOne(rotated, token);
      for (let n = 0; n < 2; n++) {
        if (!canPoll()) return;
        const slow = this._takeNext(this.slowLane, 'slowIndex');
        if (slow == null) break;
        await this._pollOne(slow, token);
      }
    }

    _takeNext(lane, cursorKey) {
      const len = lane.length;
      if (!len) return null;
      for (let i = 0; i < len; i++) {
        const idx = this[cursorKey] % len;
        this[cursorKey] = (idx + 1) % len;
        const pid = lane[idx];
        if (!this.quarantined.has(pid)) return pid;
      }
      return null;
    }

    async _pollOne(pid, token) {
      let value = null;
      if (pid === BATTERY) {
        value = await this._readBatteryVoltage();
      } else {
        const data = await this._queryMode01Raw(pid, 900);
        value = CD.Elm327Protocol.decodePid(pid, data);
      }
      if (!this.running || this.controlDepth > 0 || !this._isCurrent(token)) return;
      if (value != null) {
        this.misses.delete(pid);
        if (this.onValue) this.onValue(pid, value);
      } else {
        const misses = (this.misses.get(pid) || 0) + 1;
        this.misses.set(pid, misses);
        if (misses >= 3) this.quarantined.add(pid);
      }
    }

    _stopPolling() {
      if (this.pollTimer) { clearInterval(this.pollTimer); this.pollTimer = null; }
      this.pollingBusy = false;
    }

    _transportClosed() {
      if (this.rxWaiter) this.rxWaiter.abort();
      if (!this.running) return;
      this.running = false;
      this.controlDepth = 0;
      this._stopPolling();
      this.closeTransport();
      if (this.onDisconnected) this.onDisconnected();
    }

    disconnect() {
      this.connectToken += 1;
      const wasRunning = this.running;
      this.running = false;
      this.controlDepth = 0;
      this._stopPolling();
      this.closeTransport();
      if (wasRunning && this.onDisconnected) this.onDisconnected();
    }

    shutdown() { this.cancelConnect(); }

    // MARK: - DTC read / clear / freeze frame

    readAllCodes() {
      this._beginControl();
      return this._enqueue(async () => {
        try {
          if (!this.running) throw elmError('ارتباط با دانگل برقرار نیست.', true);
          let storedResp;
          try {
            storedResp = await this._sendCommand('03', 5000);
          } catch (e) {
            if (e && e.friendly) throw e;
            throw elmError(this._friendlyError(e), true);
          }
          if (CD.Elm327Protocol.isLinkError(storedResp)) {
            throw elmError('ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید.', true);
          }
          const report = { stored: [], pending: [], permanent: [] };
          report.stored = CD.Elm327Protocol.parseDtcResponse(storedResp, 0x43);
          report.pending = CD.Elm327Protocol.parseDtcResponse(await this._safeCommand('07', 4000), 0x47);
          report.permanent = CD.Elm327Protocol.parseDtcResponse(await this._safeCommand('0A', 4000), 0x4A);
          return report;
        } finally {
          this._endControl();
        }
      });
    }

    clearCodes() {
      this._beginControl();
      return this._enqueue(async () => {
        try {
          if (!this.running) return { ok: false, message: 'ارتباط با دانگل برقرار نیست.' };
          let resp;
          try {
            resp = await this._sendCommand('04', 5000);
          } catch (e) {
            return { ok: false, message: this._friendlyError(e) };
          }
          if (CD.Elm327Protocol.isLinkError(resp)) {
            return { ok: false, message: 'ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید.' };
          }
          const ok = resp.toUpperCase().replace(/ /g, '').includes('44');
          if (ok) {
            await sleep(350);
            return { ok: true, message: 'کدهای خطا با موفقیت از ECU پاک شدند.' };
          }
          return { ok: false, message: 'ECU درخواست پاک کردن کدها را نپذیرفت. سوئیچ را باز و دوباره تلاش کنید.' };
        } finally {
          this._endControl();
        }
      });
    }

    refreshReadiness() {
      this._beginControl();
      return this._enqueue(async () => {
        try {
          if (!this.running) return null;
          return CD.Elm327Protocol.parseReadiness(await this._safeCommand('0101', 3000));
        } finally {
          this._endControl();
        }
      });
    }

    readFreezeFrame() {
      this._beginControl();
      return this._enqueue(async () => {
        try {
          if (!this.running) return null;
          const dtcData = CD.Elm327Protocol.parseMode02(await this._safeCommand('020200', 4000), 0x02);
          if (!dtcData || dtcData.length < 2) return null;
          const a = dtcData[0], b = dtcData[1];
          if (a === 0 && b === 0) return null;
          const frame = { dtc: CD.Elm327Protocol.decodeDtc(a, b), values: {} };
          for (const pid of [0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0F, 0x11]) {
            const resp = await this._safeCommand('02' + CD.Elm327Protocol.hex2(pid) + '00', 3000);
            const d = CD.Elm327Protocol.parseMode02(resp, pid);
            const v = CD.Elm327Protocol.decodePid(pid, d);
            if (v != null) frame.values[pid] = v;
          }
          return frame;
        } finally {
          this._endControl();
        }
      });
    }

    // MARK: - Low level I/O

    _handleIncoming(text) {
      this.buffer += String(text);
      if (this.rxWaiter) this.rxWaiter.check();
    }

    _readResponse(timeoutMs) {
      return new Promise((resolve) => {
        let done = false;
        let timer = null;
        const finish = (val) => {
          if (done) return;
          done = true;
          if (timer) clearTimeout(timer);
          if (this.rxWaiter === waiter) this.rxWaiter = null;
          resolve(val);
        };
        const waiter = {
          check: () => {
            const idx = this.buffer.indexOf('>');
            if (idx >= 0) {
              const result = this.buffer.slice(0, idx);
              this.buffer = this.buffer.slice(idx + 1);
              finish(result);
            }
          },
          abort: () => {
            const result = this.buffer;
            this.buffer = '';
            finish(result);
          },
        };
        this.rxWaiter = waiter;
        timer = setTimeout(() => {
          const result = this.buffer;
          this.buffer = '';
          finish(result);
        }, timeoutMs);
        waiter.check();
      });
    }

    async _sendCommand(cmd, timeoutMs) {
      const t = this.transport;
      if (!t || !this.readerActive) throw elmError('ارتباط با دانگل برقرار نیست.', true);
      this.buffer = '';
      this.addLog('→ ' + cmd);
      await t.write(cmd + '\r');
      const response = await this._readResponse(timeoutMs);
      const compact = response.replace(/\r/g, ' ').replace(/\n/g, ' ').trim();
      const clipped = compact.length > 300 ? compact.slice(0, 300) + '…' : compact;
      this.addLog('← ' + (clipped || '(بدون پاسخ)'));
      return response;
    }

    async _safeCommand(cmd, timeoutMs) {
      try { return await this._sendCommand(cmd, timeoutMs); } catch (e) { return ''; }
    }

    async _queryMode01Raw(pid, timeoutMs) {
      const cmd = '01' + CD.Elm327Protocol.hex2(pid);
      const resp = await this._safeCommand(cmd, timeoutMs);
      return CD.Elm327Protocol.parseMode01(resp, pid);
    }

    async _readBatteryVoltage() {
      const resp = await this._safeCommand('ATRV', 700);
      return CD.Elm327Protocol.parseVoltage(resp);
    }

    closeTransport() {
      this._stopPolling();
      this.readerActive = false;
      this.buffer = '';
      if (this.rxWaiter) {
        const w = this.rxWaiter;
        this.rxWaiter = null;
        w.abort();
      }
      const t = this.transport;
      this.transport = null;
      if (t) {
        t.onData = null;
        t.onClosed = null;
        try { t.close(); } catch (e) { /* ignore */ }
      }
    }

    _friendlyError(err) {
      const msg = (err && err.message) ? err.message : String(err);
      if (err && err.friendly) return msg;
      if (msg === 'no_ecu') {
        return 'دانگل به رایانه وصل شد، اما ECU خودرو به هیچ‌یک از پروتکل‌های OBD-II پاسخ نداد. '
          + 'سوئیچ را باز کنید، از محکم بودن دانگل در پریز مطمئن شوید و دوباره تلاش کنید. '
          + 'اگر با برنامه دیگری هم وصل نشد، مشکل از دانگل یا ناسازگاری خودرو با OBD-II است.';
      }
      if (msg === 'no_adapter') {
        return 'دانگل به دستورات پاسخ نداد. مطمئن شوید دستگاه درست انتخاب شده و دانگل سالم است.';
      }
      if (/read failed|socket|closed|not_connected|disconnected|timeout|timed out/i.test(msg)) {
        return 'اتصال به دانگل برقرار نشد. مطمئن شوید دانگل روشن است، در تنظیمات بلوتوث دستگاه جفت شده و در محدوده بلوتوث قرار دارد.';
      }
      return 'اتصال به دانگل برقرار نشد. لطفاً اتصال دانگل و باز بودن سوئیچ خودرو را بررسی کنید و دوباره تلاش کنید.';
    }
  }

  function memoryStorage() {
    const m = new Map();
    return {
      getItem: (k) => (m.has(k) ? m.get(k) : null),
      setItem: (k, v) => { m.set(k, String(v)); },
      removeItem: (k) => { m.delete(k); },
    };
  }

  CD.Elm327Client = Elm327Client;
  CD.memoryStorage = memoryStorage;
})(typeof window !== 'undefined' ? window : globalThis);
