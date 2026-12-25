import Foundation

/// Persian digit formatting helpers, matching the Android app (۰-۹ and ٫ for the decimal point).
public enum FaFormat {
    private static let digits: [Character] = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]

    public static func num(_ s: String) -> String {
        var out = ""
        for ch in s {
            if let ascii = ch.asciiValue, ascii >= 48 && ascii <= 57 {
                out.append(digits[Int(ascii - 48)])
            } else if ch == "." {
                out.append("٫")
            } else {
                out.append(ch)
            }
        }
        return out
    }

    public static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        let raw = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return num(raw)
    }

    /// Formats a PID value exactly like the Android dashboard.
    public static func value(_ pid: Int, _ value: Double, persian: Bool = true) -> String {
        func f(_ format: String) -> String {
            let s = String(format: format, value)
            return persian ? num(s) : s
        }
        switch pid {
        case 0x0C, 0x0D, 0x05, 0x0F, 0x46, 0x5C:
            return f("%.0f")
        case 0x04, 0x11, 0x2E, 0x2F, 0x43, 0x45, 0x0E, 0x2D:
            return f("%.1f")
        case 0x06, 0x07, 0x08, 0x09:
            let prefix = value > 0.05 ? "+" : ""
            return prefix + f("%.1f")
        case 0x0A, 0x0B, 0x33, 0x23, 0x21, 0x31:
            return f("%.0f")
        case 0x10, 0x5E:
            return f("%.2f")
        case 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x53:
            return f("%.2f")
        case 0x30, 0x32, 0x3C:
            return f("%.0f")
        case 0x42, PID_BATTERY_VOLTAGE:
            return f("%.1f")
        case 0x1F:
            return duration(value)
        default:
            return f("%.1f")
        }
    }
}
