(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});
  const H = (n) => (n & 0xFF).toString(16).toUpperCase().padStart(2, '0');

  /// Offline demo "car + ELM327 adapter" so the whole app can be explored without a dongle.
  class SimulatorTransport {
    constructor() {
      this.displayName = 'حالت نمایشی';
      this.detail = 'خودروی شبیه‌سازی‌شده — بدون نیاز به دانگل';
      this.onData = null;
      this.onClosed = null;

      this.isOpen = false;
      this.headersOn = false;
      this.protocolNumber = 6;
      this.pendingBuffer = '';
      this.stored = ['P0171', 'P0300', 'P0420'];
      this.pending = ['P0133'];
      this.permanent = ['P0420'];

      this.startedAt = Date.now();
      this.lastDynamics = Date.now();
      this.distanceKm = 1234.0;
      this.lastSpeed = 0.0;
    }

    open() {
      return new Promise((resolve) => {
        setTimeout(() => {
          this.isOpen = true;
          this.pendingBuffer = '';
          resolve();
        }, 350);
      });
    }

    close() {
      this.isOpen = false;
    }

    write(data) {
      const text = String(data);
      if (!this.isOpen) return;
      this.pendingBuffer += text;
      for (;;) {
        const idx = this.pendingBuffer.search(/[\r\n]/);
        if (idx < 0) break;
        const cmd = this.pendingBuffer.slice(0, idx).trim();
        this.pendingBuffer = this.pendingBuffer.slice(idx + 1);
        if (!cmd) continue;
        this.handle(cmd);
      }
    }

    emit(response, delaySec) {
      setTimeout(() => {
        if (!this.isOpen) return;
        if (this.onData) this.onData(response + '\r\r>');
      }, delaySec * 1000);
    }

    handle(raw) {
      const cmd = raw.toUpperCase().replace(/ /g, '');
      let delay = 0.03;
      let response;
      switch (cmd) {
        case 'ATZ':
          this.headersOn = false;
          this.protocolNumber = 6;
          response = '\rELM327 v2.1';
          delay = 0.25;
          break;
        case 'ATI': response = 'ELM327 v2.1'; delay = 0.05; break;
        case 'AT@1': response = 'OBDII v2.1'; delay = 0.04; break;
        case 'ATE0': case 'ATE1': case 'ATL0': case 'ATL1': case 'ATS0': case 'ATS1':
        case 'ATAT0': case 'ATAT1': case 'ATAT2': case 'ATD': case 'ATKW0': case 'ATSW00':
        case 'ATIB10': case 'ATIIA10': case 'ATSI': case 'ATFI':
          response = 'OK'; delay = 0.03; break;
        case 'ATH0': this.headersOn = false; response = 'OK'; delay = 0.03; break;
        case 'ATH1': this.headersOn = true; response = 'OK'; delay = 0.03; break;
        case 'ATSP0': this.protocolNumber = 0; response = 'OK'; delay = 0.04; break;
        case 'ATDPN': response = 'A' + (this.protocolNumber === 0 ? 6 : this.protocolNumber); delay = 0.03; break;
        case 'ATDP': response = 'ISO 15765-4 (CAN 11/500)'; delay = 0.03; break;
        case 'ATRV': response = this.batteryVoltage().toFixed(1) + 'V'; delay = 0.03; break;
        case '03': response = this.dtcLine(0x43, this.stored); delay = 0.06; break;
        case '07': response = this.dtcLine(0x47, this.pending); delay = 0.06; break;
        case '0A': response = this.dtcLine(0x4A, this.permanent); delay = 0.06; break;
        case '04':
          this.stored = [];
          this.pending = [];
          response = '44'; delay = 0.08;
          break;
        case '0902': response = this.vinResponse(); delay = 0.10; break;
        default:
          if (cmd.startsWith('ATST') || cmd.startsWith('ATSP')) {
            if (cmd.startsWith('ATSP')) {
              const n = parseInt(cmd.slice(4), 10);
              if (isFinite(n)) this.protocolNumber = n;
            }
            response = 'OK'; delay = 0.03;
          } else if (cmd.length === 4 && cmd.startsWith('01')) {
            const pid = parseInt(cmd.slice(2), 16);
            response = this.mode01Response(isFinite(pid) ? pid : -1);
            delay = 0.02;
          } else if (cmd.startsWith('02') && cmd.length === 6) {
            const pid = parseInt(cmd.slice(2, 4), 16);
            response = this.freezeFrameResponse(isFinite(pid) ? pid : -1);
            delay = 0.03;
          } else {
            response = '?'; delay = 0.02;
          }
      }
      this.emit(response, delay);
    }

    // MARK: - Mode 01 responses

    mode01Response(pid) {
      if (pid === 0x00 || pid === 0x20 || pid === 0x40 || pid === 0x60) {
        if (pid === 0x60) return 'NO DATA';
        if (pid === 0x00) this.protocolNumber = 6;
        return `41 ${H(pid)} ${this.mask(pid)}`;
      }
      if (pid === 0x01) {
        const mil = this.stored.length ? 0x80 : 0;
        const a = mil | (this.stored.length ? Math.min(this.stored.length, 0x7F) : 0);
        return `41 01 ${H(a)} 07 65 04`;
      }
      if (!SimulatorTransport.supported.has(pid)) return 'NO DATA';
      const bytes = this.rawBytes(pid);
      if (!bytes) return 'NO DATA';
      return `41 ${H(pid)} ${bytes.map(H).join(' ')}`;
    }

    mask(base) {
      const bytes = [0, 0, 0, 0];
      for (let i = 0; i < 32; i++) {
        const pid = base + 1 + i;
        if (SimulatorTransport.supported.has(pid)) bytes[Math.floor(i / 8)] |= 1 << (7 - (i % 8));
      }
      return bytes.map(H).join(' ');
    }

    // MARK: - Simulated car dynamics

    car() {
      const now = Date.now();
      const t = (now - this.startedAt) / 1000;
      const dt = Math.max(0, Math.min((now - this.lastDynamics) / 1000, 5));
      const phase = (2 * Math.PI * t) / 70.0;
      const speed = Math.max(0, 55 + 45 * Math.sin(phase - Math.PI / 2) + 7 * Math.sin((2 * Math.PI * t) / 17.0));
      this.lastDynamics = now;
      this.distanceKm += (this.lastSpeed * dt) / 3600.0;
      this.lastSpeed = speed;

      const moving = speed > 2;
      const rpmBase = moving ? 820 + speed * 26 : 820;
      const rpm = Math.max(760, Math.min(4200, rpmBase + (moving ? 220 * Math.sin((2 * Math.PI * t) / 9.0) : 35 * Math.sin(t * 1.3))));
      const accelDemand = Math.max(0, Math.cos(phase)) * 45;
      const throttle = Math.max(9, Math.min(88, 11 + accelDemand + speed / 6.0 + 4 * Math.sin(t / 3.0)));
      const load = Math.max(14, Math.min(92, 16 + throttle * 0.62 + 4 * Math.sin(t / 4.0)));
      const map = Math.max(24, Math.min(99, 28 + load * 0.72));
      const maf = Math.max(2.0, 1.8 + (rpm / 1000.0) * (1.2 + (load / 100.0) * 4.6));
      const coolant = 84 + 8 * (1 - Math.exp(-t / 25.0)) + 0.6 * Math.sin(t / 9.0);
      const intake = 27 + 3.0 * Math.sin(t / 13.0) - (moving ? 2.0 : 0.0);
      const oil = 86 + 12 * (1 - Math.exp(-t / 40.0));
      const catalyst = 380 + 70 * (1 - Math.exp(-t / 20.0)) + 8 * Math.sin(t / 7.0);
      const timing = 8 + 14 * (1 - load / 100.0) + 2 * Math.sin(t / 2.0);
      const stft1 = 2.4 * Math.sin(t * 0.7) + 1.1 * Math.sin(t * 2.1);
      const ltft1 = 1.6 + 0.5 * Math.sin(t / 8.0);
      const stft2 = 1.8 * Math.sin(t * 0.6 + 1.0);
      const ltft2 = 1.1 + 0.4 * Math.sin(t / 9.0);
      const o2 = [];
      for (let i = 0; i < 9; i++) o2.push(0.45 + 0.33 * Math.sin(t * (2.4 + (i % 3) * 0.4) + i * 1.1));
      const battery = 14.1 + 0.15 * Math.sin(t / 3.7) - (rpm > 1500 ? 0.05 : 0.1);
      return {
        rpm, speed, load, coolant, intake, ambient: 24, oil, catalyst, map, maf, throttle, timing,
        stft1, ltft1, stft2, ltft2, o2,
        egr: Math.max(0, 22 * Math.sin(t / 5.0)),
        purge: 18 + 10 * Math.sin(t / 6.0),
        fuelLevel: Math.max(8, 62 - t / 900.0),
        fuelPressure: 330 + 15 * Math.sin(t / 3.0),
        railPressure: 4200 + 600 * Math.sin(t / 4.0),
        evapPa: -15 + 30 * Math.sin(t / 11.0),
        evapKpa: 101 + 0.4 * Math.sin(t / 9.0),
        baro: 101, moduleVoltage: 14.1 + 0.1 * Math.sin(t / 5.0), battery,
        runtime: 300 + t, distance: this.distanceKm, distMil: 86, warmups: 42,
      };
    }

    batteryVoltage() { return this.car().battery; }

    rawBytes(pid) {
      const c = this.car();
      const byte = (v) => Math.max(0, Math.min(255, Math.round(v)));
      const word = (v) => {
        const i = Math.max(0, Math.min(65535, Math.round(v)));
        return [(i >> 8) & 0xFF, i & 0xFF];
      };
      switch (pid) {
        case 0x04: return [byte((c.load * 255.0) / 100.0)];
        case 0x05: return [byte(c.coolant + 40)];
        case 0x06: return [byte((c.stft1 * 128.0) / 100.0 + 128)];
        case 0x07: return [byte((c.ltft1 * 128.0) / 100.0 + 128)];
        case 0x08: return [byte((c.stft2 * 128.0) / 100.0 + 128)];
        case 0x09: return [byte((c.ltft2 * 128.0) / 100.0 + 128)];
        case 0x0A: return [byte(c.fuelPressure / 3.0)];
        case 0x0B: return [byte(c.map)];
        case 0x0C: return word(c.rpm * 4.0);
        case 0x0D: return [byte(c.speed)];
        case 0x0E: return [byte((c.timing + 64) * 2)];
        case 0x0F: return [byte(c.intake + 40)];
        case 0x10: return word(c.maf * 100.0);
        case 0x11: return [byte((c.throttle * 255.0) / 100.0)];
        case 0x13: case 0x14: case 0x15: case 0x16: case 0x17: case 0x18: case 0x19: case 0x1A: case 0x1B: {
          const idx = Math.max(0, Math.min(8, pid - 0x13));
          return [byte(c.o2[idx] * 200.0)];
        }
        case 0x1F: return word(c.runtime);
        case 0x21: return word(c.distMil);
        case 0x23: return word(c.railPressure / 10.0);
        case 0x2D: return [byte((c.egr * 255.0) / 100.0)];
        case 0x2E: return [byte((c.purge * 255.0) / 100.0)];
        case 0x2F: return [byte((c.fuelLevel * 255.0) / 100.0)];
        case 0x30: return [byte(c.warmups)];
        case 0x31: return word(c.distance);
        case 0x32: return word((c.evapPa + 8192) * 4.0);
        case 0x33: return [byte(c.baro)];
        case 0x3C: return word((c.catalyst + 40) * 10.0);
        case 0x42: return word(c.moduleVoltage * 1000.0);
        case 0x43: return word((c.load * 255.0) / 100.0);
        case 0x45: return [byte((c.throttle * 255.0) / 100.0)];
        case 0x46: return [byte(c.ambient + 40)];
        case 0x53: return word(c.evapKpa * 200.0);
        case 0x5C: return [byte(c.oil + 40)];
        case 0x5E: return word(Math.max(0.6, c.maf * 0.34) * 20.0);
        default: return null;
      }
    }

    // MARK: - DTC / freeze frame / VIN

    encodeDtc(code) {
      const chars = String(code).toUpperCase().split('');
      if (chars.length !== 5) return null;
      let sys;
      switch (chars[0]) {
        case 'P': sys = 0; break;
        case 'C': sys = 1; break;
        case 'B': sys = 2; break;
        case 'U': sys = 3; break;
        default: return null;
      }
      const d1 = parseInt(chars[1], 10);
      const d2 = parseInt(chars[2], 16);
      const d3 = parseInt(chars[3], 16);
      const d4 = parseInt(chars[4], 16);
      if ([d1, d2, d3, d4].some((n) => !isFinite(n))) return null;
      const a = (sys << 6) | ((d1 & 0x03) << 4) | (d2 & 0x0F);
      const b = ((d3 & 0x0F) << 4) | (d4 & 0x0F);
      return [a, b];
    }

    dtcLine(mode, codes) {
      const out = [H(mode)];
      if (!codes.length) {
        out.push('00', '00', '00', '00', '00', '00');
      } else {
        for (const code of codes) {
          const ab = this.encodeDtc(code);
          if (ab) out.push(H(ab[0]), H(ab[1]));
        }
      }
      return out.join(' ');
    }

    freezeFrameResponse(pid) {
      if (pid === 0x02) {
        const ab = (this.stored.length && this.encodeDtc(this.stored[0])) || [0, 0];
        return `42 02 00 ${H(ab[0])} ${H(ab[1])}`;
      }
      const frames = {
        0x04: '42 04 00 AD',
        0x05: '42 05 00 83',
        0x0B: '42 0B 00 34',
        0x0C: '42 0C 00 1A F8',
        0x0D: '42 0D 00 40',
        0x0F: '42 0F 00 43',
        0x11: '42 11 00 3D',
      };
      return frames[pid] || 'NO DATA';
    }

    vinResponse() {
      const frames = [
        '10 14 49 02 01 31 44 34',
        '21 47 50 30 30 52 35 35',
        '22 42 31 32 33 34 35 36',
      ];
      if (this.headersOn) return frames.map((f) => '7E8 ' + f).join('\r');
      return frames.join('\r');
    }
  }

  SimulatorTransport.supported = new Set([
    0x01, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
    0x10, 0x11, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B,
    0x1F, 0x20, 0x21, 0x23, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x3C,
    0x40, 0x42, 0x43, 0x45, 0x46, 0x53, 0x5C, 0x5E,
  ]);

  CD.SimulatorTransport = SimulatorTransport;
})(typeof window !== 'undefined' ? window : globalThis);
