import Foundation

/// Pure ELM327 / OBD-II response parsers. Ported from the Android ParsDiag `Elm327Client`.
public enum Elm327Protocol {

    // MARK: - Hex helpers

    private static func isHex(_ s: String) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { c in
            (c.value >= 48 && c.value <= 57) || (c.value >= 65 && c.value <= 70)
        }
    }

    /// Splits a response into lines of byte values, tolerating both spaced ("41 00 BE 3F")
    /// and compact ("4100BE3F") answers as well as CAN headers and ISO-TP index prefixes.
    public static func parseHexLines(_ resp: String) -> [[Int]] {
        var lines: [[Int]] = []
        for rawLine in resp.components(separatedBy: .newlines) {
            var s = rawLine.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if s.isEmpty { continue }
            s = s.replacingOccurrences(of: "SEARCHING...", with: "")
                .replacingOccurrences(of: "SEARCHING", with: "")
                .trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            if let colon = s.firstIndex(of: ":"), s.distance(from: s.startIndex, to: colon) <= 4 {
                s = String(s[s.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
            if s.isEmpty { continue }
            let parts = s.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if parts.isEmpty { continue }

            var vals: [Int] = []
            var ok = true

            if parts.count == 1, isHex(parts[0]), parts[0].count >= 4, parts[0].count % 2 == 0 {
                let chars = Array(parts[0])
                var i = 0
                while i + 1 < chars.count {
                    if let v = Int(String(chars[i...i + 1]), radix: 16) { vals.append(v) }
                    i += 2
                }
            } else {
                for (i, p) in parts.enumerated() {
                    if p.count == 2, isHex(p), let v = Int(p, radix: 16) {
                        vals.append(v)
                    } else if i == 0, p.count >= 3, p.count <= 8, isHex(p) {
                        // CAN header token (e.g. 7E8) - ignore
                    } else if p.count >= 4, p.count % 2 == 0, isHex(p) {
                        let chars = Array(p)
                        var j = 0
                        while j + 1 < chars.count {
                            if let v = Int(String(chars[j...j + 1]), radix: 16) { vals.append(v) }
                            j += 2
                        }
                    } else {
                        ok = false
                        break
                    }
                }
            }
            if ok && !vals.isEmpty { lines.append(vals) }
        }
        return lines
    }

    // MARK: - Mode 01

    public static func parseMode01(_ resp: String, pid: Int) -> [UInt8]? {
        for line in parseHexLines(resp) {
            if line.count < 2 { continue }
            for i in 0..<(line.count - 1) {
                if line[i] == 0x41 && line[i + 1] == pid {
                    let start = i + 2
                    if start >= line.count { return [] }
                    return line[start...].map { UInt8($0 & 0xFF) }
                }
            }
        }
        return nil
    }

    public static func parseReadiness(_ resp: String) -> Readiness? {
        guard let d = parseMode01(resp, pid: 0x01), d.count >= 4 else { return nil }
        var r = Readiness()
        let a = Int(d[0]), b = Int(d[1]), c = Int(d[2]), e = Int(d[3])
        r.milOn = (a & 0x80) != 0
        r.dtcCount = a & 0x7F

        func add(_ name: String, _ supported: Bool, _ incomplete: Bool) {
            guard supported else { return }
            if incomplete { r.notReady.append(name) } else { r.ready.append(name) }
        }
        add("نقص احتراق (Misfire)", (b & 0x01) != 0, (c & 0x01) != 0)
        add("سیستم سوخت", (b & 0x02) != 0, (c & 0x02) != 0)
        add("اجزای جامع", (b & 0x04) != 0, (c & 0x04) != 0)
        add("کاتالیست", (b & 0x08) != 0, (c & 0x08) != 0)
        add("کاتالیست گرم‌شونده", (b & 0x10) != 0, (c & 0x10) != 0)
        add("EVAP", (b & 0x20) != 0, (c & 0x20) != 0)
        add("هوای ثانویه", (b & 0x40) != 0, (c & 0x40) != 0)
        add("مبرد A/C", (b & 0x80) != 0, (c & 0x80) != 0)
        add("سنسور اکسیژن", (e & 0x01) != 0, (e & 0x10) != 0)
        add("هیتر سنسور اکسیژن", (e & 0x02) != 0, (e & 0x20) != 0)
        add("EGR", (e & 0x04) != 0, (e & 0x40) != 0)
        return r
    }

    public static func parseSupported(_ data: [UInt8], base: Int) -> Set<Int> {
        var out = Set<Int>()
        guard data.count >= 4 else { return out }
        for i in 0..<32 {
            let b = Int(data[i / 8])
            if ((b >> (7 - (i % 8))) & 1) == 1 {
                out.insert(base + 1 + i)
            }
        }
        return out
    }

    /// Mode 02 response: 42 <pid> <frame> <data...>
    public static func parseMode02(_ resp: String, pid: Int) -> [UInt8]? {
        for line in parseHexLines(resp) {
            if line.count < 3 { continue }
            for i in 0..<(line.count - 2) {
                if line[i] == 0x42 && line[i + 1] == pid {
                    let start = i + 3
                    if start >= line.count { return [] }
                    return line[start...].map { UInt8($0 & 0xFF) }
                }
            }
        }
        return nil
    }

    public static func decodePid(_ pid: Int, _ d: [UInt8]?) -> Double? {
        guard let d = d else { return nil }
        func b(_ i: Int) -> Int { Int(d[i]) }
        func w(_ i: Int) -> Int { Int(d[i]) * 256 + Int(d[i + 1]) }
        switch pid {
        case 0x04: return d.count >= 1 ? Double(b(0)) * 100.0 / 255.0 : nil
        case 0x05: return d.count >= 1 ? Double(b(0)) - 40.0 : nil
        case 0x06, 0x07, 0x08, 0x09:
            return d.count >= 1 ? (Double(b(0)) - 128.0) * 100.0 / 128.0 : nil
        case 0x0A: return d.count >= 1 ? Double(b(0)) * 3.0 : nil
        case 0x0B: return d.count >= 1 ? Double(b(0)) : nil
        case 0x0C: return d.count >= 2 ? Double(w(0)) / 4.0 : nil
        case 0x0D: return d.count >= 1 ? Double(b(0)) : nil
        case 0x0E: return d.count >= 1 ? Double(b(0)) / 2.0 - 64.0 : nil
        case 0x0F: return d.count >= 1 ? Double(b(0)) - 40.0 : nil
        case 0x10: return d.count >= 2 ? Double(w(0)) / 100.0 : nil
        case 0x11: return d.count >= 1 ? Double(b(0)) * 100.0 / 255.0 : nil
        case 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B:
            return d.count >= 1 ? Double(b(0)) / 200.0 : nil
        case 0x1F: return d.count >= 2 ? Double(w(0)) : nil
        case 0x21: return d.count >= 2 ? Double(w(0)) : nil
        case 0x23: return d.count >= 2 ? Double(w(0)) * 10.0 : nil
        case 0x2D: return d.count >= 1 ? Double(b(0)) * 100.0 / 255.0 : nil
        case 0x2E: return d.count >= 1 ? Double(b(0)) * 100.0 / 255.0 : nil
        case 0x2F: return d.count >= 1 ? Double(b(0)) * 100.0 / 255.0 : nil
        case 0x30: return d.count >= 1 ? Double(b(0)) : nil
        case 0x31: return d.count >= 2 ? Double(w(0)) : nil
        case 0x32: return d.count >= 2 ? Double(w(0)) / 4.0 - 8192.0 : nil
        case 0x33: return d.count >= 1 ? Double(b(0)) : nil
        case 0x3C: return d.count >= 2 ? Double(w(0)) / 10.0 - 40.0 : nil
        case 0x42: return d.count >= 2 ? Double(w(0)) / 1000.0 : nil
        case 0x43: return d.count >= 2 ? Double(w(0)) * 100.0 / 255.0 : nil
        case 0x45: return d.count >= 1 ? Double(b(0)) * 100.0 / 255.0 : nil
        case 0x46: return d.count >= 1 ? Double(b(0)) - 40.0 : nil
        case 0x53: return d.count >= 2 ? Double(w(0)) / 200.0 : nil
        case 0x5C: return d.count >= 1 ? Double(b(0)) - 40.0 : nil
        case 0x5E: return d.count >= 2 ? Double(w(0)) / 20.0 : nil
        default: return nil
        }
    }

    // MARK: - DTCs

    public static func parseDtcResponse(_ resp: String, modeByte: Int = 0x43) -> [String] {
        var codes = Set<String>()
        var ordered: [String] = []
        var payload: [Int] = []

        func appendPairs(_ p: [Int]) {
            var i = 0
            while i + 1 < p.count {
                let a = p[i] & 0xFF
                let b = p[i + 1] & 0xFF
                if !(a == 0 && b == 0) {
                    let code = decodeDtc(a, b)
                    if !codes.contains(code) {
                        codes.insert(code)
                        ordered.append(code)
                    }
                }
                i += 2
            }
        }

        for line in parseHexLines(resp) {
            if line.isEmpty { continue }
            var start = 0
            if line[0] != modeByte && line.count > 1 && line[1] == modeByte {
                // CAN line that still contains the ISO-TP length byte ("7E8 06 43 ...")
                start = 1
            }
            if line[start] == modeByte {
                appendPairs(payload)
                payload.removeAll()
                payload.append(contentsOf: line[(start + 1)...])
            } else if !payload.isEmpty {
                payload.append(contentsOf: line)
            }
        }
        appendPairs(payload)
        return ordered
    }

    public static func decodeDtc(_ a: Int, _ b: Int) -> String {
        let sys: [Character] = ["P", "C", "B", "U"]
        let letter = sys[(a >> 6) & 0x03]
        let d1 = (a >> 4) & 0x03
        let d2 = a & 0x0F
        let d3 = (b >> 4) & 0x0F
        let d4 = b & 0x0F
        return String(format: "%@%d%X%X%X", String(letter), d1, d2, d3, d4)
    }

    // MARK: - VIN

    public static func parseVin(_ resp: String) -> String? {
        var groupOrder: [String] = []
        var groups: [String: [[Int]]] = [:]
        var headerless: [[Int]] = []

        for rawLine in resp.components(separatedBy: .newlines) {
            let s = rawLine.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if s.isEmpty { continue }
            let parts = s.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            var vals: [Int] = []
            var header: String? = nil
            var ok = true
            for (i, p) in parts.enumerated() {
                if p.count == 2, isHex(p), let v = Int(p, radix: 16) {
                    vals.append(v)
                } else if i == 0, p.count >= 3, p.count <= 8, isHex(p) {
                    header = p
                } else {
                    ok = false
                    break
                }
            }
            if !ok || vals.isEmpty { continue }
            if let h = header {
                if groups[h] == nil { groupOrder.append(h); groups[h] = [] }
                groups[h]!.append(vals)
            } else {
                headerless.append(vals)
            }
        }

        for h in groupOrder {
            if let frames = groups[h], let vin = extractVinFromFrames(frames) { return vin }
        }
        if !headerless.isEmpty {
            var normalized: [[Int]] = []
            for f in headerless {
                if f.count > 5 && f[0] != 0x49 && f[3] == 0x49 && f[4] == 0x02 {
                    normalized.append(Array(f.dropFirst(3)))
                } else {
                    normalized.append(f)
                }
            }
            if let vin = extractVinFromFrames(normalized) { return vin }
        }
        var all: [Int] = []
        for h in groupOrder { for f in groups[h] ?? [] { all.append(contentsOf: f) } }
        for f in headerless { all.append(contentsOf: f) }
        return extractAsciiAfterVinMarker(all)
    }

    private static func extractVinFromFrames(_ frames: [[Int]]) -> String? {
        var payloadBytes: [Int] = []
        var multiFrameStarted = false
        var expectedLen = -1

        for frame in frames {
            if frame.isEmpty { continue }
            let pci = frame[0]
            let type = (pci >> 4) & 0x0F
            if type == 0 {
                let len = pci & 0x0F
                var i = 1
                while i < frame.count && i - 1 < len {
                    payloadBytes.append(frame[i])
                    i += 1
                }
                break
            } else if type == 1 {
                if frame.count < 2 { continue }
                expectedLen = ((pci & 0x0F) << 8) | (frame[1] & 0xFF)
                payloadBytes.append(contentsOf: frame.dropFirst(2))
                multiFrameStarted = true
            } else if type == 2 && multiFrameStarted {
                payloadBytes.append(contentsOf: frame.dropFirst())
            }
            if expectedLen > 0 && payloadBytes.count >= expectedLen { break }
        }
        if payloadBytes.isEmpty {
            for frame in frames { payloadBytes.append(contentsOf: frame) }
        }
        if expectedLen > 0 && payloadBytes.count > expectedLen {
            payloadBytes = Array(payloadBytes.prefix(expectedLen))
        }
        return extractAsciiAfterVinMarker(payloadBytes)
    }

    private static func extractAsciiAfterVinMarker(_ bytes: [Int]) -> String? {
        var sb = ""
        var collecting = false
        var i = 0
        while i < bytes.count && sb.count < 17 {
            let b = bytes[i]
            if i + 1 < bytes.count && b == 0x49 && bytes[i + 1] == 0x02 {
                collecting = true
                i += 2
                while i < bytes.count && bytes[i] >= 0x00 && bytes[i] <= 0x05 { i += 1 }
                continue
            }
            if collecting {
                if b >= 0x30 && b <= 0x39 {
                    sb.append(Character(UnicodeScalar(b)!)); i += 1; continue
                }
                if b >= 0x41 && b <= 0x5A {
                    sb.append(Character(UnicodeScalar(b)!)); i += 1; continue
                }
                if b >= 0x61 && b <= 0x7A {
                    sb.append(Character(UnicodeScalar(b - 32)!)); i += 1; continue
                }
                collecting = false
            }
            i += 1
        }
        if sb.count == 17, sb.range(of: "^[A-HJ-NPR-Z0-9]{17}$", options: .regularExpression) != nil {
            return sb
        }
        return nil
    }

    // MARK: - Misc

    public static func parseVoltage(_ resp: String) -> Double? {
        guard let r = resp.range(of: "(\\d+(?:\\.\\d+)?)\\s*V", options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let text = resp[r].filter { $0.isNumber || $0 == "." }
        guard let v = Double(text), v > 3.0 && v < 30.0 else { return nil }
        return v
    }

    public static func looksLikeElm(_ resp: String) -> Bool {
        let s = resp.uppercased()
        return s.contains("ELM") || s.contains("OBD") || s.contains("OK") || s.contains("?")
    }

    public static func isLinkError(_ resp: String) -> Bool {
        let u = resp.uppercased()
        return u.contains("UNABLE TO CONNECT") || u.contains("BUS ERROR")
            || u.contains("CAN ERROR") || u.contains("STOPPED")
            || u.contains("FB ERROR") || u.contains("DATA ERROR")
    }

    public static func compact(_ s: String, limit: Int = 240) -> String {
        let c = s.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        return c.count > limit ? String(c.prefix(limit)) + "…" : c
    }

    public static func protocolLabel(_ p: Int) -> String {
        switch p {
        case 1: return "J1850 PWM"
        case 2: return "J1850 VPW"
        case 3: return "ISO 9141-2"
        case 4: return "KWP 5-baud"
        case 5: return "KWP fast"
        case 6: return "CAN 11bit/500k"
        case 7: return "CAN 29bit/500k"
        case 8: return "CAN 11bit/250k"
        case 9: return "CAN 29bit/250k"
        default: return "protocol \(p)"
        }
    }

    public static func protocolNumber(fromDPN dpn: String) -> Int {
        for ch in dpn.uppercased().reversed() {
            if let ascii = ch.asciiValue {
                if ascii >= 48 && ascii <= 57 { return Int(ascii - 48) }
                if ascii >= 65 && ascii <= 67 { return 10 + Int(ascii - 65) }
            }
        }
        return -1
    }

    public static func protocolName(fromDPN dpn: String) -> String {
        let n = protocolNumber(fromDPN: dpn)
        switch n {
        case 1: return "SAE J1850 PWM"
        case 2: return "SAE J1850 VPW"
        case 3: return "ISO 9141-2"
        case 4: return "ISO 14230-4 (KWP 5 baud)"
        case 5: return "ISO 14230-4 KWP، سریع"
        case 6: return "ISO 15765-4 CAN، ۱۱ بیت، ۵۰۰ کیلوبیت"
        case 7: return "ISO 15765-4 CAN، ۲۹ بیت، ۵۰۰ کیلوبیت"
        case 8: return "ISO 15765-4 CAN، ۱۱ بیت، ۲۵۰ کیلوبیت"
        case 9: return "ISO 15765-4 CAN، ۲۹ بیت، ۲۵۰ کیلوبیت"
        case 10: return "SAE J1939 CAN"
        case 11: return "CAN USER1"
        case 12: return "CAN USER2"
        default: return "OBD-II"
        }
    }
}
