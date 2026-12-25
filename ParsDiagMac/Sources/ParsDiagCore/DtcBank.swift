import Foundation

/// Persian DTC descriptions loaded from `codes_fa.properties` (the same bank used by the Android app).
public final class DtcBank {
    private var map: [String: String] = [:]

    public init(entries: [String: String]) {
        self.map = entries
    }

    public convenience init(contentsOf url: URL) {
        var entries: [String: String] = [:]
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            for rawLine in text.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("!") { continue }
                if let eq = line.firstIndex(of: "=") {
                    let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces).uppercased()
                    let value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                    if !key.isEmpty && !value.isEmpty { entries[key] = value }
                }
            }
        }
        self.init(entries: entries)
    }

    public static let fallback = DtcBank(entries: [
        "P0171": "مخلوط سوخت خیلی رقیق — بانک ۱",
        "P0300": "احتراق تصادفی/چند سیلندر تشخیص داده شد",
        "P0420": "بازده سیستم کاتالیست زیر آستانه 1",
        "P0133": "مدار سنسور O2 بانک پاسخ آهسته 1 سنسور 1",
    ])

    public var count: Int { map.count }

    public func describe(_ code: String) -> String {
        if let d = map[code.uppercased()] { return d }
        return "توضیح فارسی این کد در بانک کدها موجود نیست."
    }

    public static func systemLabel(_ code: String) -> String {
        guard let first = code.uppercased().first else { return "" }
        let sys: String
        switch first {
        case "P": sys = "پیشرانه"
        case "C": sys = "شاسی"
        case "B": sys = "بدنه"
        case "U": sys = "شبکه"
        default: sys = "عمومی"
        }
        return "\(sys) • \(first)"
    }
}
