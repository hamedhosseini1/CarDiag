import Foundation

/// The parameter catalog shown on the dashboard, mirroring the Android ParsDiag app.
public enum PidCatalog {

    public static let categories: [PidCategory] = [
        PidCategory("موتور و احتراق", icon: "wrench.and.screwdriver.fill", pids: [
            PidDef(0x0C, "دور موتور", "RPM"),
            PidDef(0x04, "بار موتور", "٪"),
            PidDef(0x05, "دمای مایع خنک‌کننده", "°C"),
            PidDef(0x11, "وضعیت دریچه گاز", "٪"),
            PidDef(0x0E, "زمان جرقه (Advance)", "°"),
            PidDef(0x43, "بار مطلق موتور", "٪"),
            PidDef(0x45, "دریچه گاز نسبی", "٪"),
            PidDef(0x5C, "دمای روغن موتور", "°C"),
            PidDef(0x1F, "زمان روشن بودن موتور", ""),
            PidDef(0x30, "تعداد گرم شدن از آخرین پاک‌سازی", ""),
        ]),
        PidCategory("هوا و تنفس", icon: "wind", pids: [
            PidDef(0x0B, "فشار منیفولد هوا", "kPa"),
            PidDef(0x0F, "دمای هوای ورودی", "°C"),
            PidDef(0x10, "دبی هوای ورودی (MAF)", "g/s"),
            PidDef(0x33, "فشار هوا (بارومتریک)", "kPa"),
            PidDef(0x46, "دمای محیط", "°C"),
        ]),
        PidCategory("آلایندگی و سنسور اکسیژن", icon: "leaf.fill", pids: [
            PidDef(0x3C, "دمای کاتالیست", "°C"),
            PidDef(0x2D, "بازخورد EGR", "٪"),
            PidDef(0x13, "ولتاژ سنسور اکسیژن ۱", "V"),
            PidDef(0x14, "ولتاژ سنسور اکسیژن ۲", "V"),
            PidDef(0x15, "ولتاژ سنسور اکسیژن ۳", "V"),
            PidDef(0x16, "ولتاژ سنسور اکسیژن ۴", "V"),
            PidDef(0x17, "ولتاژ سنسور اکسیژن ۵", "V"),
            PidDef(0x18, "ولتاژ سنسور اکسیژن ۶", "V"),
            PidDef(0x19, "ولتاژ سنسور اکسیژن ۷", "V"),
            PidDef(0x1A, "ولتاژ سنسور اکسیژن ۸", "V"),
            PidDef(0x1B, "ولتاژ سنسور اکسیژن ۹", "V"),
            PidDef(0x32, "فشار مخزن EVAP", "Pa"),
            PidDef(0x53, "فشار مطلق EVAP", "kPa"),
        ]),
        PidCategory("سوخت", icon: "fuelpump.fill", pids: [
            PidDef(0x0A, "فشار سوخت", "kPa"),
            PidDef(0x23, "فشار ریل سوخت", "kPa"),
            PidDef(0x2F, "سطح سوخت", "٪"),
            PidDef(0x5E, "نرخ مصرف سوخت", "L/h"),
            PidDef(0x2E, "تصفیه کانیستر EVAP", "٪"),
            PidDef(0x06, "تصحیح سوخت کوتاه‌مدت (بانک ۱)", "٪"),
            PidDef(0x07, "تصحیح سوخت بلندمدت (بانک ۱)", "٪"),
            PidDef(0x08, "تصحیح سوخت کوتاه‌مدت (بانک ۲)", "٪"),
            PidDef(0x09, "تصحیح سوخت بلندمدت (بانک ۲)", "٪"),
        ]),
        PidCategory("برق و باتری", icon: "bolt.fill", pids: [
            PidDef(PID_BATTERY_VOLTAGE, "ولتاژ باتری", "V"),
            PidDef(0x42, "ولتاژ ماژول", "V"),
        ]),
        PidCategory("سفر و مسافت", icon: "car.fill", pids: [
            PidDef(0x0D, "سرعت خودرو", "km/h"),
            PidDef(0x31, "مسافت از آخرین پاک‌سازی", "km"),
            PidDef(0x21, "مسافت با چراغ چک روشن", "km"),
        ]),
    ]

    public static let requestedPids: [Int] = {
        var seen = Set<Int>()
        var out: [Int] = []
        func add(_ p: Int) { if !seen.contains(p) { seen.insert(p); out.append(p) } }
        add(PID_BATTERY_VOLTAGE)
        for c in categories { for d in c.pids { add(d.pid) } }
        return out
    }()

    public static func pidDef(_ pid: Int) -> PidDef? {
        for c in categories {
            if let d = c.pids.first(where: { $0.pid == pid }) { return d }
        }
        return nil
    }

    public static func name(_ pid: Int) -> String {
        if pid == PID_BATTERY_VOLTAGE { return "ولتاژ باتری" }
        switch pid {
        case 0x0C: return "دور موتور"
        case 0x0D: return "سرعت خودرو"
        case 0x05: return "دمای مایع خنک‌کننده"
        case 0x04: return "بار موتور"
        case 0x0B: return "فشار منیفولد هوا"
        case 0x0F: return "دمای هوای ورودی"
        case 0x11: return "وضعیت دریچه گاز"
        default: return pidDef(pid)?.name ?? String(format: "PID %02X", pid)
        }
    }

    public static func unit(_ pid: Int) -> String {
        if pid == PID_BATTERY_VOLTAGE { return "V" }
        switch pid {
        case 0x0C: return "RPM"
        case 0x0D: return "km/h"
        case 0x05, 0x0F: return "°C"
        case 0x04, 0x11: return "٪"
        case 0x0B: return "kPa"
        default: return pidDef(pid)?.unit ?? ""
        }
    }

    /// Categories filtered down to the PIDs the connected ECU actually supports.
    public static func availableCategories(supported: Set<Int>) -> [PidCategory] {
        var out: [PidCategory] = []
        for c in categories {
            let pids = c.pids.filter { $0.pid == PID_BATTERY_VOLTAGE || supported.contains($0.pid) }
            if !pids.isEmpty {
                out.append(PidCategory(c.title, icon: c.icon, pids: pids))
            }
        }
        return out
    }
}
