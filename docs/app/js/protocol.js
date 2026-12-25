(function (root) {
  'use strict';
  const CD = (root.CD = root.CD || {});

  /// Pure ELM327 / OBD-II response parsers. Ported 1:1 from the ParsDiag Mac/Android client.
  const Hex = {
    isHex(s) { return s.length > 0 && /^[0-9A-F]+$/.test(s); },
    pad2(n) { return (n & 0xFF).toString(16).toUpperCase().padStart(2, '0'); },
    hex2(n) { return (n & 0xFF).toString(16).toUpperCase().padStart(2, '0'); },
  };

  /// Splits a response into lines of byte values, tolerating spaced ("41 00 BE 3F"),
  /// compact ("4100BE3F") answers, CAN headers and ISO-TP index prefixes.
  function parseHexLines(resp) {
    const lines = [];
    const rawLines = String(resp == null ? '' : resp).split(/\r\n|\n|\r/);
    for (let rawLine of rawLines) {
      let s = rawLine.trim().toUpperCase();
      if (!s) continue;
      s = s.replace(/SEARCHING\.\.\./g, '').replace(/SEARCHING/g, '').trim();
      if (!s) continue;
      const colon = s.indexOf(':');
      if (colon >= 0 && colon <= 4) s = s.slice(colon + 1).trim();
      if (!s) continue;
      const parts = s.split(/[ \t]+/).filter(Boolean);
      if (!parts.length) continue;
      const vals = [];
      let ok = true;
      if (parts.length === 1 && Hex.isHex(parts[0]) && parts[0].length >= 4 && parts[0].length % 2 === 0) {
        for (let i = 0; i + 1 < parts[0].length; i += 2) {
          vals.push(parseInt(parts[0].slice(i, i + 2), 16));
        }
      } else {
        for (let i = 0; i < parts.length; i++) {
          const p = parts[i];
          if (p.length === 2 && Hex.isHex(p)) {
            vals.push(parseInt(p, 16));
          } else if (i === 0 && p.length >= 3 && p.length <= 8 && Hex.isHex(p)) {
            // CAN header token (e.g. 7E8) - ignore
          } else if (p.length >= 4 && p.length % 2 === 0 && Hex.isHex(p)) {
            for (let j = 0; j + 1 < p.length; j += 2) vals.push(parseInt(p.slice(j, j + 2), 16));
          } else {
            ok = false;
            break;
          }
        }
      }
      if (ok && vals.length) lines.push(vals);
    }
    return lines;
  }

  function parseMode01(resp, pid) {
    for (const line of parseHexLines(resp)) {
      if (line.length < 2) continue;
      for (let i = 0; i < line.length - 1; i++) {
        if (line[i] === 0x41 && line[i + 1] === pid) {
          const start = i + 2;
          if (start >= line.length) return [];
          return line.slice(start).map((v) => v & 0xFF);
        }
      }
    }
    return null;
  }

  function parseReadiness(resp) {
    const d = parseMode01(resp, 0x01);
    if (!d || d.length < 4) return null;
    const r = { milOn: false, dtcCount: 0, ready: [], notReady: [] };
    const a = d[0], b = d[1], c = d[2], e = d[3];
    r.milOn = (a & 0x80) !== 0;
    r.dtcCount = a & 0x7F;
    function add(name, supported, incomplete) {
      if (!supported) return;
      if (incomplete) r.notReady.push(name); else r.ready.push(name);
    }
    add('نقص احتراق (Misfire)', (b & 0x01) !== 0, (c & 0x01) !== 0);
    add('سیستم سوخت', (b & 0x02) !== 0, (c & 0x02) !== 0);
    add('اجزای جامع', (b & 0x04) !== 0, (c & 0x04) !== 0);
    add('کاتالیست', (b & 0x08) !== 0, (c & 0x08) !== 0);
    add('کاتالیست گرم‌شونده', (b & 0x10) !== 0, (c & 0x10) !== 0);
    add('EVAP', (b & 0x20) !== 0, (c & 0x20) !== 0);
    add('هوای ثانویه', (b & 0x40) !== 0, (c & 0x40) !== 0);
    add('مبرد A/C', (b & 0x80) !== 0, (c & 0x80) !== 0);
    add('سنسور اکسیژن', (e & 0x01) !== 0, (e & 0x10) !== 0);
    add('هیتر سنسور اکسیژن', (e & 0x02) !== 0, (e & 0x20) !== 0);
    add('EGR', (e & 0x04) !== 0, (e & 0x40) !== 0);
    return r;
  }

  function parseSupported(data, base) {
    const out = new Set();
    if (!data || data.length < 4) return out;
    for (let i = 0; i < 32; i++) {
      const b = data[Math.floor(i / 8)];
      if (((b >> (7 - (i % 8))) & 1) === 1) out.add(base + 1 + i);
    }
    return out;
  }

  /// Mode 02 response: 42 <pid> <frame> <data...>
  function parseMode02(resp, pid) {
    for (const line of parseHexLines(resp)) {
      if (line.length < 3) continue;
      for (let i = 0; i < line.length - 2; i++) {
        if (line[i] === 0x42 && line[i + 1] === pid) {
          const start = i + 3;
          if (start >= line.length) return [];
          return line.slice(start).map((v) => v & 0xFF);
        }
      }
    }
    return null;
  }

  function decodePid(pid, d) {
    if (!d) return null;
    const b = (i) => d[i];
    const w = (i) => d[i] * 256 + d[i + 1];
    switch (pid) {
      case 0x04: return d.length >= 1 ? (b(0) * 100.0) / 255.0 : null;
      case 0x05: return d.length >= 1 ? b(0) - 40.0 : null;
      case 0x06: case 0x07: case 0x08: case 0x09:
        return d.length >= 1 ? ((b(0) - 128.0) * 100.0) / 128.0 : null;
      case 0x0A: return d.length >= 1 ? b(0) * 3.0 : null;
      case 0x0B: return d.length >= 1 ? b(0) : null;
      case 0x0C: return d.length >= 2 ? w(0) / 4.0 : null;
      case 0x0D: return d.length >= 1 ? b(0) : null;
      case 0x0E: return d.length >= 1 ? b(0) / 2.0 - 64.0 : null;
      case 0x0F: return d.length >= 1 ? b(0) - 40.0 : null;
      case 0x10: return d.length >= 2 ? w(0) / 100.0 : null;
      case 0x11: return d.length >= 1 ? (b(0) * 100.0) / 255.0 : null;
      case 0x13: case 0x14: case 0x15: case 0x16: case 0x17: case 0x18: case 0x19: case 0x1A: case 0x1B:
        return d.length >= 1 ? b(0) / 200.0 : null;
      case 0x1F: return d.length >= 2 ? w(0) : null;
      case 0x21: return d.length >= 2 ? w(0) : null;
      case 0x23: return d.length >= 2 ? w(0) * 10.0 : null;
      case 0x2D: return d.length >= 1 ? (b(0) * 100.0) / 255.0 : null;
      case 0x2E: return d.length >= 1 ? (b(0) * 100.0) / 255.0 : null;
      case 0x2F: return d.length >= 1 ? (b(0) * 100.0) / 255.0 : null;
      case 0x30: return d.length >= 1 ? b(0) : null;
      case 0x31: return d.length >= 2 ? w(0) : null;
      case 0x32: return d.length >= 2 ? w(0) / 4.0 - 8192.0 : null;
      case 0x33: return d.length >= 1 ? b(0) : null;
      case 0x3C: return d.length >= 2 ? w(0) / 10.0 - 40.0 : null;
      case 0x42: return d.length >= 2 ? w(0) / 1000.0 : null;
      case 0x43: return d.length >= 2 ? (w(0) * 100.0) / 255.0 : null;
      case 0x45: return d.length >= 1 ? (b(0) * 100.0) / 255.0 : null;
      case 0x46: return d.length >= 1 ? b(0) - 40.0 : null;
      case 0x53: return d.length >= 2 ? w(0) / 200.0 : null;
      case 0x5C: return d.length >= 1 ? b(0) - 40.0 : null;
      case 0x5E: return d.length >= 2 ? w(0) / 20.0 : null;
      default: return null;
    }
  }

  // MARK: - DTCs

  function parseDtcResponse(resp, modeByte) {
    if (modeByte == null) modeByte = 0x43;
    const seen = new Set();
    const ordered = [];
    let payload = [];

    function appendPairs(p) {
      let i = 0;
      while (i + 1 < p.length) {
        const a = p[i] & 0xFF, b = p[i + 1] & 0xFF;
        if (!(a === 0 && b === 0)) {
          const code = decodeDtc(a, b);
          if (!seen.has(code)) { seen.add(code); ordered.push(code); }
        }
        i += 2;
      }
    }

    for (const line of parseHexLines(resp)) {
      if (!line.length) continue;
      let start = 0;
      if (line[0] !== modeByte && line.length > 1 && line[1] === modeByte) start = 1;
      if (line[start] === modeByte) {
        appendPairs(payload);
        payload = [];
        payload.push(...line.slice(start + 1));
      } else if (payload.length) {
        payload.push(...line);
      }
    }
    appendPairs(payload);
    return ordered;
  }

  function decodeDtc(a, b) {
    const sys = ['P', 'C', 'B', 'U'];
    const letter = sys[(a >> 6) & 0x03];
    const d1 = (a >> 4) & 0x03;
    const d2 = a & 0x0F;
    const d3 = (b >> 4) & 0x0F;
    const d4 = b & 0x0F;
    return letter + String(d1) + d2.toString(16).toUpperCase() + d3.toString(16).toUpperCase() + d4.toString(16).toUpperCase();
  }

  // MARK: - VIN

  function extractVinFromFrames(frames) {
    let payloadBytes = [];
    let multiFrameStarted = false;
    let expectedLen = -1;
    for (const frame of frames) {
      if (!frame.length) continue;
      const pci = frame[0];
      const type = (pci >> 4) & 0x0F;
      if (type === 0) {
        const len = pci & 0x0F;
        let i = 1;
        while (i < frame.length && i - 1 < len) { payloadBytes.push(frame[i]); i++; }
        break;
      } else if (type === 1) {
        if (frame.length < 2) continue;
        expectedLen = ((pci & 0x0F) << 8) | (frame[1] & 0xFF);
        payloadBytes.push(...frame.slice(2));
        multiFrameStarted = true;
      } else if (type === 2 && multiFrameStarted) {
        payloadBytes.push(...frame.slice(1));
      }
      if (expectedLen > 0 && payloadBytes.length >= expectedLen) break;
    }
    if (!payloadBytes.length) {
      for (const frame of frames) payloadBytes.push(...frame);
    }
    if (expectedLen > 0 && payloadBytes.length > expectedLen) payloadBytes = payloadBytes.slice(0, expectedLen);
    return extractAsciiAfterVinMarker(payloadBytes);
  }

  function extractAsciiAfterVinMarker(bytes) {
    let sb = '';
    let collecting = false;
    let i = 0;
    while (i < bytes.length && sb.length < 17) {
      const b = bytes[i];
      if (i + 1 < bytes.length && b === 0x49 && bytes[i + 1] === 0x02) {
        collecting = true;
        i += 2;
        while (i < bytes.length && bytes[i] >= 0x00 && bytes[i] <= 0x05) i++;
        continue;
      }
      if (collecting) {
        if (b >= 0x30 && b <= 0x39) { sb += String.fromCharCode(b); i++; continue; }
        if (b >= 0x41 && b <= 0x5A) { sb += String.fromCharCode(b); i++; continue; }
        if (b >= 0x61 && b <= 0x7A) { sb += String.fromCharCode(b - 32); i++; continue; }
        collecting = false;
      }
      i++;
    }
    if (sb.length === 17 && /^[A-HJ-NPR-Z0-9]{17}$/.test(sb)) return sb;
    return null;
  }

  function parseVin(resp) {
    const groupOrder = [];
    const groups = new Map();
    const headerless = [];
    const rawLines = String(resp == null ? '' : resp).split(/\r\n|\n|\r/);
    for (const rawLine of rawLines) {
      let s = rawLine.trim().toUpperCase();
      if (!s) continue;
      // ELM327 prints multi-frame answers as "0: 49 02 01 …", "1: 47 50 …" when headers are off.
      s = s.replace(/^[0-9A-F]{1,4}:\s*/, '');
      if (!s) continue;
      const parts = s.split(/[ \t]+/).filter(Boolean);
      const vals = [];
      let header = null;
      let ok = true;
      for (let i = 0; i < parts.length; i++) {
        const p = parts[i];
        if (p.length === 2 && Hex.isHex(p)) {
          vals.push(parseInt(p, 16));
        } else if (i === 0 && p.length >= 3 && p.length <= 8 && Hex.isHex(p)) {
          header = p;
        } else { ok = false; break; }
      }
      if (!ok || !vals.length) continue;
      if (header) {
        if (!groups.has(header)) { groupOrder.push(header); groups.set(header, []); }
        groups.get(header).push(vals);
      } else {
        headerless.push(vals);
      }
    }
    for (const h of groupOrder) {
      const vin = extractVinFromFrames(groups.get(h));
      if (vin) return vin;
    }
    if (headerless.length) {
      const normalized = headerless.map((f) =>
        (f.length > 5 && f[0] !== 0x49 && f[3] === 0x49 && f[4] === 0x02) ? f.slice(3) : f
      );
      const vin = extractVinFromFrames(normalized);
      if (vin) return vin;
    }
    const all = [];
    for (const h of groupOrder) for (const f of groups.get(h)) all.push(...f);
    for (const f of headerless) all.push(...f);
    return extractAsciiAfterVinMarker(all);
  }

  // MARK: - Misc

  function parseVoltage(resp) {
    const m = /(\d+(?:\.\d+)?)\s*V/i.exec(String(resp == null ? '' : resp));
    if (!m) return null;
    const text = m[0].replace(/[^0-9.]/g, '');
    const v = parseFloat(text);
    if (!isFinite(v) || v <= 3.0 || v >= 30.0) return null;
    return v;
  }

  function looksLikeElm(resp) {
    const s = String(resp == null ? '' : resp).toUpperCase();
    return s.includes('ELM') || s.includes('OBD') || s.includes('OK') || s.includes('?');
  }

  function isLinkError(resp) {
    const u = String(resp == null ? '' : resp).toUpperCase();
    return u.includes('UNABLE TO CONNECT') || u.includes('BUS ERROR') || u.includes('CAN ERROR')
      || u.includes('STOPPED') || u.includes('FB ERROR') || u.includes('DATA ERROR');
  }

  function compact(s, limit) {
    if (limit == null) limit = 240;
    const c = String(s == null ? '' : s).replace(/\r/g, ' ').replace(/\n/g, ' ').split(/[ \t]+/).filter(Boolean).join(' ');
    return c.length > limit ? c.slice(0, limit) + '…' : c;
  }

  function protocolLabel(p) {
    switch (p) {
      case 1: return 'J1850 PWM';
      case 2: return 'J1850 VPW';
      case 3: return 'ISO 9141-2';
      case 4: return 'KWP 5-baud';
      case 5: return 'KWP fast';
      case 6: return 'CAN 11bit/500k';
      case 7: return 'CAN 29bit/500k';
      case 8: return 'CAN 11bit/250k';
      case 9: return 'CAN 29bit/250k';
      default: return 'protocol ' + p;
    }
  }

  function protocolNumber(fromDPN) {
    const s = String(fromDPN == null ? '' : fromDPN).toUpperCase();
    for (let i = s.length - 1; i >= 0; i--) {
      const c = s.charCodeAt(i);
      if (c >= 48 && c <= 57) return c - 48;
      if (c >= 65 && c <= 67) return 10 + (c - 65);
    }
    return -1;
  }

  function protocolName(fromDPN) {
    const n = protocolNumber(fromDPN);
    switch (n) {
      case 1: return 'SAE J1850 PWM';
      case 2: return 'SAE J1850 VPW';
      case 3: return 'ISO 9141-2';
      case 4: return 'ISO 14230-4 (KWP 5 baud)';
      case 5: return 'ISO 14230-4 KWP، سریع';
      case 6: return 'ISO 15765-4 CAN، ۱۱ بیت، ۵۰۰ کیلوبیت';
      case 7: return 'ISO 15765-4 CAN، ۲۹ بیت، ۵۰۰ کیلوبیت';
      case 8: return 'ISO 15765-4 CAN، ۱۱ بیت، ۲۵۰ کیلوبیت';
      case 9: return 'ISO 15765-4 CAN، ۲۹ بیت، ۲۵۰ کیلوبیت';
      case 10: return 'SAE J1939 CAN';
      case 11: return 'CAN USER1';
      case 12: return 'CAN USER2';
      default: return 'OBD-II';
    }
  }

  CD.Elm327Protocol = {
    isHex: Hex.isHex,
    hex2: Hex.hex2,
    parseHexLines, parseMode01, parseReadiness, parseSupported, parseMode02, decodePid,
    parseDtcResponse, decodeDtc, parseVin, parseVoltage, looksLikeElm, isLinkError, compact,
    protocolLabel, protocolNumber, protocolName,
  };
})(typeof window !== 'undefined' ? window : globalThis);
