(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});

  /// Persian DTC descriptions loaded from codes_fa.properties (the same bank as Android/Mac).
  class DtcBank {
    constructor(entries) {
      this.map = new Map();
      if (entries) {
        if (entries instanceof Map) {
          for (const [k, v] of entries) this.map.set(String(k).toUpperCase(), v);
        } else {
          for (const k of Object.keys(entries)) this.map.set(String(k).toUpperCase(), entries[k]);
        }
      }
    }

    /// Parses Java-properties style `KEY=value` lines.
    static fromText(text) {
      const entries = new Map();
      const lines = String(text || '').split(/\r?\n/);
      for (const rawLine of lines) {
        const line = rawLine.trim();
        if (!line || line.startsWith('#') || line.startsWith('!')) continue;
        const eq = line.indexOf('=');
        if (eq < 0) continue;
        const key = line.slice(0, eq).trim().toUpperCase();
        const value = line.slice(eq + 1).trim();
        if (key && value) entries.set(key, value);
      }
      return new DtcBank(entries);
    }

    static get fallback() {
      return new DtcBank({
        P0171: 'مخلوط سوخت خیلی رقیق — بانک ۱',
        P0300: 'احتراق تصادفی/چند سیلندر تشخیص داده شد',
        P0420: 'بازده سیستم کاتالیست زیر آستانه 1',
        P0133: 'مدار سنسور O2 بانک پاسخ آهسته 1 سنسور 1',
      });
    }

    get count() { return this.map.size; }

    describe(code) {
      const k = String(code || '').toUpperCase();
      if (this.map.has(k)) return this.map.get(k);
      return 'توضیح فارسی این کد در بانک کدها موجود نیست.';
    }

    static systemLabel(code) {
      const first = String(code || '').toUpperCase().charAt(0);
      if (!first) return '';
      let sys;
      switch (first) {
        case 'P': sys = 'پیشرانه'; break;
        case 'C': sys = 'شاسی'; break;
        case 'B': sys = 'بدنه'; break;
        case 'U': sys = 'شبکه'; break;
        default: sys = 'عمومی';
      }
      return `${sys} • ${first}`;
    }
  }

  CD.DtcBank = DtcBank;
})(typeof window !== 'undefined' ? window : globalThis);
