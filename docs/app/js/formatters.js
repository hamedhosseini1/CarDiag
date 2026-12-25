(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

  /// Persian digit formatting helpers, matching the Android/Mac app (۰-۹ and ٫ for the decimal point).
  function num(s) {
    let out = '';
    for (const ch of String(s)) {
      const c = ch.charCodeAt(0);
      if (c >= 48 && c <= 57) out += digits[c - 48];
      else if (ch === '.') out += '٫';
      else out += ch;
    }
    return out;
  }

  function pad2(n) { return String(n).padStart(2, '0'); }

  function duration(seconds) {
    const total = Math.max(0, Math.floor(seconds));
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = total % 60;
    const raw = h > 0 ? `${h}:${pad2(m)}:${pad2(s)}` : `${pad2(m)}:${pad2(s)}`;
    return num(raw);
  }

  function fixed(v, decimals) {
    if (!isFinite(v)) return '0';
    return v.toFixed(decimals);
  }

  /// Formats a PID value exactly like the ParsDiag dashboard.
  function value(pid, val, persian) {
    if (persian == null) persian = true;
    const f = (dec) => persian ? num(fixed(val, dec)) : fixed(val, dec);
    switch (pid) {
      case 0x0C: case 0x0D: case 0x05: case 0x0F: case 0x46: case 0x5C:
        return f(0);
      case 0x04: case 0x11: case 0x2E: case 0x2F: case 0x43: case 0x45: case 0x0E: case 0x2D:
        return f(1);
      case 0x06: case 0x07: case 0x08: case 0x09: {
        const prefix = val > 0.05 ? '+' : '';
        return prefix + f(1);
      }
      case 0x0A: case 0x0B: case 0x33: case 0x23: case 0x21: case 0x31:
        return f(0);
      case 0x10: case 0x5E:
        return f(2);
      case 0x13: case 0x14: case 0x15: case 0x16: case 0x17: case 0x18: case 0x19: case 0x1A: case 0x1B: case 0x53:
        return f(2);
      case 0x30: case 0x32: case 0x3C:
        return f(0);
      case 0x42: case -1:
        return f(1);
      case 0x1F:
        return duration(val);
      default:
        return f(1);
    }
  }

  CD.FaFormat = { num, duration, value, fixed, pad2 };
})(typeof window !== 'undefined' ? window : globalThis);
