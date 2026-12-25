import Foundation

/// Battery voltage is not a standard OBD PID; it is read with the adapter's ATRV command.
public let PID_BATTERY_VOLTAGE = -1

public struct Readiness: Equatable {
    public var milOn: Bool = false
    public var dtcCount: Int = 0
    public var ready: [String] = []
    public var notReady: [String] = []
    public init() {}
}

public struct DtcReport: Equatable {
    public var stored: [String] = []
    public var pending: [String] = []
    public var permanent: [String] = []
    public init() {}
    public var isEmpty: Bool { stored.isEmpty && pending.isEmpty && permanent.isEmpty }
}

/// Snapshot of the parameters at the moment the DTC was stored (mode 02).
public struct FreezeFrame: Equatable {
    public var dtc: String = ""
    /// PID -> decoded value
    public var values: [Int: Double] = [:]
    public init() {}
}

public struct PidDef: Identifiable, Hashable {
    public let pid: Int
    public let name: String
    public let unit: String
    public var id: Int { pid }
    public init(_ pid: Int, _ name: String, _ unit: String) {
        self.pid = pid
        self.name = name
        self.unit = unit
    }
}

public struct PidCategory: Identifiable {
    public let id: String
    public let title: String
    public let icon: String
    public let pids: [PidDef]
    public init(_ title: String, icon: String, pids: [PidDef]) {
        self.id = title
        self.icon = icon
        self.title = title
        self.pids = pids
    }
}

public struct LiveSample: Identifiable, Equatable {
    public let id = UUID()
    public let time: Date
    public let value: Double
    public init(time: Date, value: Double) {
        self.time = time
        self.value = value
    }
}

/// One selectable parameter for the live chart.
public struct ChartOption: Identifiable, Hashable {
    public let pid: Int
    public let title: String
    public let unit: String
    public let min: Double
    public let max: Double
    public var id: Int { pid }
    public init(pid: Int, title: String, unit: String, min: Double, max: Double) {
        self.pid = pid
        self.title = title
        self.unit = unit
        self.min = min
        self.max = max
    }
}

public enum ChartOptions {
    public static let all: [ChartOption] = [
        ChartOption(pid: 0x0C, title: "دور موتور", unit: "RPM", min: 0, max: 8000),
        ChartOption(pid: 0x0D, title: "سرعت", unit: "km/h", min: 0, max: 240),
        ChartOption(pid: 0x05, title: "دمای آب", unit: "°C", min: 0, max: 140),
        ChartOption(pid: 0x04, title: "بار موتور", unit: "٪", min: 0, max: 100),
        ChartOption(pid: 0x11, title: "دریچه گاز", unit: "٪", min: 0, max: 100),
        ChartOption(pid: 0x0B, title: "فشار منیفولد", unit: "kPa", min: 0, max: 255),
    ]
}
