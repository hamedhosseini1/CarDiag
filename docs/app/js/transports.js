(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});

  /// Transport implementations for the Electron renderer. Every transport exposes the small
  /// Elm327Transport interface used by `Elm327Client`: { displayName, detail, onData, onClosed,
  /// open(), write(text), close() }.

  // MARK: - Classic Bluetooth SPP / USB serial (Web Serial)

  class SerialTransport {
    constructor(opts) {
      opts = opts || {};
      this.port = opts.port || null;
      this.baudRate = opts.baudRate || 38400;
      this.displayName = opts.name || 'دانگل بلوتوث کلاسیک (SPP)';
      this.detail = opts.detail || ('پورت سریال ' + this.baudRate.toLocaleString('en-US') + ' baud');
      this.onData = null;
      this.onClosed = null;
      this.reader = null;
      this.writer = null;
      this.closing = false;
      this.keepReading = false;
    }

    async open() {
      if (!this.port) throw new Error('پورت سریالی انتخاب نشده است.');
      this.closing = false;
      this.keepReading = true;
      await this.port.open({
        baudRate: this.baudRate,
        dataBits: 8,
        stopBits: 1,
        parity: 'none',
        bufferSize: 4096,
        flowControl: 'none',
      });
      this.reader = this.port.readable.getReader();
      this.writer = this.port.writable.getWriter();
      this._readLoop();
    }

    async _readLoop() {
      const decoder = new TextDecoder();
      try {
        for (;;) {
          const { value, done } = await this.reader.read();
          if (done) break;
          if (!this.keepReading) break;
          if (value && value.length) {
            const text = decoder.decode(value, { stream: true });
            if (text && this.onData) this.onData(text);
          }
        }
      } catch (e) {
        // A Bluetooth SPP link that drops raises here; reported through onClosed below.
      }
      if (!this.closing && this.onClosed) this.onClosed();
    }

    write(data) {
      if (!this.writer) return Promise.reject(new Error('پورت سریال باز نیست.'));
      return this.writer.write(new TextEncoder().encode(String(data)));
    }

    close() {
      this.closing = true;
      this.keepReading = false;
      const finish = async () => {
        try { if (this.reader) await this.reader.cancel(); } catch (e) { /* ignore */ }
        try { if (this.reader) this.reader.releaseLock(); } catch (e) { /* ignore */ }
        try { if (this.writer) this.writer.releaseLock(); } catch (e) { /* ignore */ }
        this.reader = null;
        this.writer = null;
        try { if (this.port) await this.port.close(); } catch (e) { /* ignore */ }
      };
      finish();
    }
  }

  // MARK: - Bluetooth LE (Web Bluetooth)

  const BLE_OPTIONAL_SERVICES = [
    0xfff0, 0xffe0, 0xffe5, 0xff00, 0x18f0, 0xfff1, 0xffe1,
    'e7810a71-73ae-499d-8c15-faa9aef0c3f2',
    '49535343-fe7d-4ae5-8fa9-9fafd205e455',
    '0000fff0-0000-1000-8000-00805f9b34fb',
    '0000ffe0-0000-1000-8000-00805f9b34fb',
  ];

  // Service UUIDs that ELM327 BLE dongles commonly expose, best first.
  const BLE_PREFERRED = [
    '0000fff0-0000-1000-8000-00805f9b34fb',
    '0000ffe0-0000-1000-8000-00805f9b34fb',
    'e7810a71-73ae-499d-8c15-faa9aef0c3f2',
    '49535343-fe7d-4ae5-8fa9-9fafd205e455',
    '0000ffe5-0000-1000-8000-00805f9b34fb',
    '0000ff00-0000-1000-8000-00805f9b34fb',
    '000018f0-0000-1000-8000-00805f9b34fb',
  ];

  function uuidRank(uuid) {
    const i = BLE_PREFERRED.indexOf(String(uuid).toLowerCase());
    return i < 0 ? 99 : i;
  }

  class BLETransport {
    constructor(opts) {
      opts = opts || {};
      this.device = opts.device || null;
      this.server = null;
      this.writeChar = null;
      this.notifyChar = null;
      this.displayName = opts.name || 'دانگل بلوتوث کم‌مصرف (BLE)';
      this.detail = 'بلوتوث کم‌مصرف (BLE)';
      this.onData = null;
      this.onClosed = null;
      this.closing = false;
      this._valueHandler = null;
      this._writeTail = Promise.resolve();
      this._notifyChain = Promise.resolve();
    }

    async open() {
      if (!navigator.bluetooth) throw new Error('Web Bluetooth در این نسخه در دسترس نیست.');
      this.closing = false;
      // The app normally opens the chooser itself (so the device list can be shown in the app UI)
      // and passes the chosen device in; the fallback keeps the transport usable standalone.
      const device = this.device || await navigator.bluetooth.requestDevice({
        acceptAllDevices: true,
        optionalServices: BLE_OPTIONAL_SERVICES,
      });
      this.device = device;
      this.displayName = device.name || this.displayName;
      device.addEventListener('gattserverdisconnected', () => {
        if (!this.closing && this.onClosed) this.onClosed();
      });
      this.server = await device.gatt.connect();
      const services = await this.server.getPrimaryServices();
      const ranked = services.slice().sort((a, b) => uuidRank(a.uuid) - uuidRank(b.uuid));

      const candidates = [];
      for (const svc of ranked) {
        let chars = [];
        try { chars = await svc.getCharacteristics(); } catch (e) { continue; }
        const notify = chars.find((c) => c.properties.notify || c.properties.indicate) || null;
        const write = chars.find((c) => c.properties.writeWithoutResponse || c.properties.write) || null;
        if (write) candidates.push({ svc, notify, write });
      }
      if (!candidates.length) {
        try { this.server.disconnect(); } catch (e) { /* ignore */ }
        throw new Error('این دستگاه سرویس قابل نوشتن OBD پیدا نکرد.');
      }
      const chosen = candidates[0];
      this.writeChar = chosen.write;
      this.notifyChar = chosen.notify || chosen.write;

      if (this.notifyChar) {
        try {
          this._valueHandler = (event) => {
            const dv = event.target.value;
            let text = '';
            for (let i = 0; i < dv.byteLength; i++) text += String.fromCharCode(dv.getUint8(i));
            if (text && this.onData) this.onData(text);
          };
          this.notifyChar.addEventListener('characteristicvaluechanged', this._valueHandler);
          await this.notifyChar.startNotifications();
        } catch (e) {
          throw new Error('اشتراک در اعلان‌های دانگل BLE ناموفق بود.');
        }
      }
    }

    write(data) {
      const ch = this.writeChar;
      if (!ch) return Promise.reject(new Error('دانگل BLE آماده نیست.'));
      const bytes = new TextEncoder().encode(String(data));
      // Serialise GATT writes: Chromium rejects overlapping operations on the same characteristic.
      const run = this._writeTail.then(async () => {
        if (ch.properties.writeWithoutResponse && ch.writeValueWithoutResponse) {
          await ch.writeValueWithoutResponse(bytes);
        } else if (ch.writeValueWithResponse) {
          await ch.writeValueWithResponse(bytes);
        } else {
          await ch.writeValue(bytes);
        }
      });
      this._writeTail = run.then(() => {}, () => {});
      return run;
    }

    async close() {
      this.closing = true;
      const ch = this.notifyChar;
      try {
        if (ch && this._valueHandler) ch.removeEventListener('characteristicvaluechanged', this._valueHandler);
        if (ch && ch.stopNotifications) await ch.stopNotifications();
      } catch (e) { /* ignore */ }
      try { if (this.device && this.device.gatt && this.device.gatt.connected) this.device.gatt.disconnect(); } catch (e) { /* ignore */ }
      this.writeChar = null;
      this.notifyChar = null;
    }
  }

  // MARK: - WiFi ELM327 via main-process TCP bridge

  let wifiHooksInstalled = false;
  const wifiHandlers = new Map();

  function installWifiHooks() {
    if (wifiHooksInstalled) return;
    wifiHooksInstalled = true;
    const bridge = root.parsdiag && root.parsdiag.wifi;
    if (!bridge) return;
    bridge.onData((p) => {
      const h = wifiHandlers.get(p.id);
      if (h && h.data) h.data(p.data);
    });
    bridge.onClosed((p) => {
      const h = wifiHandlers.get(p.id);
      if (h && !h.closing && h.closed) h.closed();
    });
  }

  class WiFiTransport {
    constructor(opts) {
      opts = opts || {};
      this.host = (opts.host || '192.168.0.10').trim();
      this.port = parseInt(opts.port, 10) || 35000;
      this.id = null;
      this.displayName = `دانگل وای‌فای (${this.host})`;
      this.detail = `TCP ${this.host}:${this.port}`;
      this.onData = null;
      this.onClosed = null;
      this.closing = false;
    }

    async open() {
      installWifiHooks();
      const bridge = root.parsdiag && root.parsdiag.wifi;
      if (!bridge) throw new Error('پل شبکه در دسترس نیست.');
      let connected;
      try {
        connected = await bridge.connect(this.host, this.port);
      } catch (e) {
        const raw = (e && e.message) ? e.message : String(e);
        if (/timeout|timed out/i.test(raw)) throw new Error('اتصال به آداپتور وای‌فای زمان‌بر شد؛ IP و پورت را بررسی کنید.');
        if (/refused/i.test(raw)) throw new Error('آداپتور اتصال را رد کرد؛ پورت را بررسی کنید.');
        throw new Error('اتصال به آداپتور وای‌فای برقرار نشد: ' + raw);
      }
      this.id = connected.id;
      wifiHandlers.set(this.id, {
        data: (text) => { if (this.onData) this.onData(text); },
        closed: () => { if (!this.closing && this.onClosed) this.onClosed(); },
        closing: false,
      });
      if (connected.greeting) this.onData && this.onData(connected.greeting);
    }

    write(data) {
      const bridge = root.parsdiag && root.parsdiag.wifi;
      if (!this.id || !bridge) return Promise.reject(new Error('اتصال وای‌فای برقرار نیست.'));
      bridge.write(this.id, String(data));
      return Promise.resolve();
    }

    close() {
      this.closing = true;
      const h = wifiHandlers.get(this.id);
      if (h) { h.closing = true; wifiHandlers.delete(this.id); }
      const bridge = root.parsdiag && root.parsdiag.wifi;
      if (this.id && bridge) bridge.close(this.id);
      this.id = null;
    }
  }

  CD.SerialTransport = SerialTransport;
  CD.BLETransport = BLETransport;
  CD.WiFiTransport = WiFiTransport;
  CD.BLE_OPTIONAL_SERVICES = BLE_OPTIONAL_SERVICES;
  CD.BLE_PREFERRED = BLE_PREFERRED;
  CD.uuidRank = uuidRank;
})(typeof window !== 'undefined' ? window : globalThis);
