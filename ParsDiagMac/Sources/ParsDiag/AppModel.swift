import Foundation
import SwiftUI
import Combine
import IOBluetooth

/// High-frequency live telemetry. Kept in its own observable object, separate from
/// `AppModel`, so a burst of OBD responses never invalidates the whole app shell.
public struct LiveSnapshot: Equatable {
    public var values: [Int: Double] = [:]
    public var history: [Int: [LiveSample]] = [:]

    public init() {}
}

/// Trip computer values, published about once per second (the dashboard does not
/// need them re-rendered on every fast telemetry tick).
public struct TripSummary: Equatable {
    public var tripDistanceKm: Double = 0
    public var tripFuelLiters: Double = 0
    public var tripMovingTime: TimeInterval = 0
    public var tripTime: TimeInterval = 0
    public var fuelRateLph: Double = 0

    public init() {}

    public var fuelPer100: Double? {
        guard tripDistanceKm > 0.05, tripFuelLiters > 0 else { return nil }
        return tripFuelLiters / tripDistanceKm * 100.0
    }

    public var averageSpeed: Double {
        guard tripMovingTime > 1 else { return 0 }
        return tripDistanceKm / (tripMovingTime / 3600.0)
    }
}

/// Publishes live values/history as coalesced snapshots (about 4 times per second).
public final class LiveData: ObservableObject {
    @Published public var snapshot = LiveSnapshot()
    public var values: [Int: Double] { snapshot.values }
    public var history: [Int: [LiveSample]] { snapshot.history }
    public init() {}
}

/// Category-row values, published at a slower cadence (about once every 2 seconds).
/// The long list of parameter rows is expensive for SwiftUI to lay out, so it is
/// deliberately decoupled from the fast gauge/chart updates.
public final class CategoryValues: ObservableObject {
    @Published public var values: [Int: Double] = [:]
    public init() {}
}

/// Trip computer summary, published once per second.
public final class TripData: ObservableObject {
    @Published public var summary = TripSummary()
    public init() {}
}

/// Revision counter for the diagnostics log, isolated from the dashboard state.
public final class DiagnosticsModel: ObservableObject {
    @Published public var revision: Int = 0
    public init() {}
}

/// Observable application state. Bridges the ELM327 client (callbacks on the main queue)
/// to SwiftUI views and keeps the demo mode, trip computer and code reader in sync.
@MainActor
public final class AppModel: ObservableObject {

    public enum ConnectionState: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    public enum Tab: String, CaseIterable, Identifiable {
        case dashboard
        case codes
        public var id: String { rawValue }
        public var title: String { self == .dashboard ? "داشبورد" : "کدهای خطا" }
        public var icon: String { self == .dashboard ? "gauge" : "exclamationmark.triangle.fill" }
    }

    // MARK: Published state (low frequency — connection, codes, navigation)

    @Published public var state: ConnectionState = .idle
    @Published public var supported: Set<Int> = []
    @Published public var protocolName: String = ""
    @Published public var vin: String = ""
    @Published public var adapterName: String = ""
    @Published public var deviceName: String = ""
    @Published public var deviceDetail: String = ""
    @Published public var isDemo = false

    @Published public var readiness: Readiness?
    @Published public var report: DtcReport?
    @Published public var freezeFrame: FreezeFrame?
    @Published public var codesLoading = false
    @Published public var codesError: String?
    @Published public var clearing = false
    @Published public var lastCodesRead: Date?

    @Published public var tab: Tab = .dashboard
    @Published public var chartPid: Int = 0x0C
    @Published public var showDiagnostics = false
    @Published public var showSettings = false
    @Published public var chartWindow: Int = 60
    @Published public var connectSeconds = 0

    /// Live values/history/trip computer (published at a throttled cadence).
    public let live = LiveData()
    /// Slow-lane category values (published about once every 2 seconds).
    public let categories = CategoryValues()
    /// Trip computer summary (published once per second).
    public let trip = TripData()
    /// Diagnostics log revision (published separately from the main model).
    public let diagnostics = DiagnosticsModel()

    public let client = Elm327Client()
    public let dtcBank: DtcBank

    // MARK: Non-published canonical state

    private var currentValues: [Int: Double] = [:]
    private var currentHistory: [Int: [LiveSample]] = [:]
    private var liveDirty = false
    private var tickCount = 0

    private var rawTripDistanceKm = 0.0
    private var rawTripFuelLiters = 0.0
    private var rawTripMovingTime: TimeInterval = 0
    private var rawTripTime: TimeInterval = 0
    private var rawFuelRateLph = 0.0

    private var ticker: Timer?
    private var flushTimer: Timer?
    private var connectTicker: Timer?
    private var tripStart = Date()
    private var lastIntegration = Date()
    private var cancellables = Set<AnyCancellable>()
    private var activeTransport: Elm327Transport?
    private var sessionGeneration = 0

    private static let maxHistory = 90
    private static let lastDeviceKey = "cd_last_device"
    /// Coalescing interval for live data (≈4 UI refreshes/second, regardless of PID rate).
    /// Faster than the ELM327 sweep, yet cheap enough for SwiftUI to redraw smoothly.
    private static let liveFlushInterval: TimeInterval = 0.25

    public init() {
        let bank = AppResources.loadDtcBank()
        self.dtcBank = bank
        let savedWindow = UserDefaults.standard.integer(forKey: "cd_chart_window")
        self.chartWindow = savedWindow > 0 ? savedWindow : 60
        wireClient()
    }

    /// Convenience read-only views of the latest live snapshot.
    public var values: [Int: Double] { live.snapshot.values }
    public var history: [Int: [LiveSample]] { live.snapshot.history }

    // MARK: - Client wiring

    private func wireClient() {
        client.onConnected = { [weak self] name, pids in
            guard let self = self else { return }
            self.protocolName = name
            self.supported = pids
            self.state = .connected
            self.tab = .dashboard
            self.resetTrip()
            self.startTicker()
            // Let the first live sweep reach the dashboard before pausing the bus
            // to read trouble codes, freeze frame and readiness.
            let generation = self.sessionGeneration
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                guard let self = self, self.sessionGeneration == generation, case .connected = self.state else { return }
                self.readCodes(silent: true)
            }
        }
        client.onReadiness = { [weak self] r in
            self?.readiness = r
        }
        client.onVin = { [weak self] v in
            self?.vin = v
        }
        client.onValue = { [weak self] pid, value in
            self?.ingest(pid: pid, value: value)
        }
        client.onDisconnected = { [weak self] in
            guard let self = self else { return }
            if case .connected = self.state {
                self.state = .idle
                self.deviceDetail = "ارتباط قطع شد"
            }
            self.stopTicker()
        }
        client.onConnectionError = { [weak self] message in
            guard let self = self else { return }
            self.stopConnectTicker()
            self.stopTicker()
            self.state = .failed(message)
        }
    }

    // MARK: - Connecting

    public func connectDemo() {
        isDemo = true
        adapterName = "ELM327 v2.1 (نمایشی)"
        deviceName = "حالت نمایشی"
        deviceDetail = "خودروی شبیه‌سازی‌شده — بدون نیاز به دانگل"
        begin(transport: SimulatorTransport())
    }

    public func connectClassic(_ device: IOBluetoothDevice) {
        isDemo = false
        deviceName = device.name ?? "دانگل بلوتوث"
        deviceDetail = device.addressString ?? ""
        saveLastDevice(kind: "classic", name: deviceName, identifier: device.addressString ?? "")
        begin(transport: BluetoothRFCOMMTransport(device: device))
    }

    public func connectBLE(_ info: BLEDeviceInfo) {
        isDemo = false
        deviceName = info.name
        deviceDetail = "BLE"
        saveLastDevice(kind: "ble", name: info.name, identifier: info.id.uuidString)
        begin(transport: BluetoothLETransport(peripheral: info.peripheral))
    }

    public func connectSerial(_ info: SerialDeviceInfo) {
        isDemo = false
        deviceName = info.name
        deviceDetail = "سریال USB"
        saveLastDevice(kind: "serial", name: info.name, identifier: info.path)
        begin(transport: SerialTransport(path: info.path))
    }

    private func begin(transport: Elm327Transport) {
        sessionGeneration &+= 1
        activeTransport = transport
        clearSessionData()
        state = .connecting
        connectSeconds = 0
        startConnectTicker()
        client.connect(transport: transport, requestedPids: PidCatalog.requestedPids)
    }

    public func cancelConnect() {
        sessionGeneration &+= 1
        client.cancelConnect()
        stopConnectTicker()
        activeTransport = nil
        state = .idle
    }

    public func disconnect() {
        sessionGeneration &+= 1
        client.disconnect()
        stopTicker()
        stopConnectTicker()
        state = .idle
        activeTransport = nil
    }

    /// Stops all periodic refreshes without clearing the current values. Used by the
    /// offline screenshot renderer right after it seeds demo history.
    public func freezeForSnapshot() {
        stopTicker()
        stopConnectTicker()
        client.shutdown()
    }

    public func retryLastConnection() {
        switch state {
        case .failed:
            if isDemo {
                connectDemo()
            } else if let transport = activeTransport {
                sessionGeneration &+= 1
                clearSessionData()
                state = .connecting
                connectSeconds = 0
                startConnectTicker()
                client.connect(transport: transport, requestedPids: PidCatalog.requestedPids)
            }
        default:
            break
        }
    }

    private func clearSessionData() {
        currentValues = [:]
        currentHistory = [:]
        liveDirty = false
        live.snapshot = LiveSnapshot()
        categories.values = [:]
        supported = []
        protocolName = ""
        vin = ""
        readiness = nil
        report = nil
        freezeFrame = nil
        codesError = nil
        lastCodesRead = nil
        rawFuelRateLph = 0
        resetTrip()
    }

    private func resetTrip() {
        rawTripDistanceKm = 0
        rawTripFuelLiters = 0
        rawTripTime = 0
        rawTripMovingTime = 0
        rawFuelRateLph = 0
        tripStart = Date()
        lastIntegration = Date()
        tickCount = 0
        liveDirty = true
        categories.values = [:]
        trip.summary = TripSummary()
    }

    // MARK: - Saved device

    public struct SavedDevice: Codable {
        public var kind: String
        public var name: String
        public var identifier: String
    }

    public var savedDevice: SavedDevice? {
        guard let data = UserDefaults.standard.data(forKey: AppModel.lastDeviceKey) else { return nil }
        return try? JSONDecoder().decode(SavedDevice.self, from: data)
    }

    private func saveLastDevice(kind: String, name: String, identifier: String) {
        let d = SavedDevice(kind: kind, name: name, identifier: identifier)
        if let data = try? JSONEncoder().encode(d) {
            UserDefaults.standard.set(data, forKey: AppModel.lastDeviceKey)
        }
    }

    // MARK: - Live values (hot path — no SwiftUI publishes here)

    private func ingest(pid: Int, value: Double) {
        let now = Date()
        currentValues[pid] = value
        if pid == 0x0C || pid == 0x0D || pid == 0x05 || pid == 0x04 || pid == 0x11 || pid == 0x0B || pid == PID_BATTERY_VOLTAGE {
            var arr = currentHistory[pid] ?? []
            arr.append(LiveSample(time: now, value: value))
            if arr.count > AppModel.maxHistory {
                arr.removeFirst(arr.count - AppModel.maxHistory)
            }
            currentHistory[pid] = arr
        }
        // Fuel rate: direct PID 0x5E, otherwise derived from MAF (0x10) like the Android app.
        if pid == 0x5E {
            rawFuelRateLph = value
        } else if pid == 0x10 {
            if !supported.contains(0x5E) {
                rawFuelRateLph = value * 0.3287
            }
        }
        if pid == 0x0D || pid == 0x5E || pid == 0x10 {
            integrateTrip(now: now)
        }
        liveDirty = true
    }

    private func integrateTrip(now: Date) {
        let dt = max(0, min(now.timeIntervalSince(lastIntegration), 3.0))
        lastIntegration = now
        let speed = currentValues[0x0D] ?? 0
        if speed > 0.5 {
            rawTripDistanceKm += speed * dt / 3600.0
            rawTripMovingTime += dt
        }
        rawTripFuelLiters += rawFuelRateLph * dt / 3600.0
    }

    /// Publishes the coalesced live snapshot on the main thread.
    private func flushLive() {
        guard liveDirty else { return }
        liveDirty = false
        var snap = LiveSnapshot()
        snap.values = currentValues
        snap.history = currentHistory
        live.snapshot = snap
    }

    /// Builds the trip summary from the canonical (non-published) state.
    private func currentTripSummary() -> TripSummary {
        var s = TripSummary()
        s.tripDistanceKm = rawTripDistanceKm
        s.tripFuelLiters = rawTripFuelLiters
        s.tripMovingTime = rawTripMovingTime
        s.tripTime = rawTripTime
        s.fuelRateLph = rawFuelRateLph
        return s
    }

    // MARK: - Timers

    private func startTicker() {
        stopTicker()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in
                guard case .connected = model.state else { return }
                model.tickCount &+= 1
                model.rawTripTime = Date().timeIntervalSince(model.tripStart)
                model.trip.summary = model.currentTripSummary()
                // The long category list is the most expensive part of the dashboard
                // to lay out; refresh it every other second instead of continuously.
                if model.tickCount % 2 == 1 {
                    model.categories.values = model.currentValues
                }
                model.diagnostics.revision &+= 1
            }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t

        // Coalesce UI refreshes: live values publish at most ~4 times/second even if
        // the adapter streams responses much faster than that.
        let f = Timer(timeInterval: AppModel.liveFlushInterval, repeats: true) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in
                model.flushLive()
            }
        }
        RunLoop.main.add(f, forMode: .common)
        flushTimer = f
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        flushTimer?.invalidate()
        flushTimer = nil
    }

    private func startConnectTicker() {
        stopConnectTicker()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in
                if case .connecting = model.state {
                    model.connectSeconds += 1
                    model.diagnostics.revision &+= 1
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        connectTicker = t
    }

    private func stopConnectTicker() {
        connectTicker?.invalidate()
        connectTicker = nil
    }

    public var connectingStage: String {
        switch connectSeconds {
        case 0...1: return "باز کردن کانال ارتباطی با دانگل…"
        case 2...4: return "شناسایی دانگل ELM327…"
        case 5...9: return "جستجوی پروتکل خودرو (CAN / KWP / ISO)…"
        case 10...15: return "در حال تلاش روی پروتکل‌های جایگزین…"
        default: return "خواندن اطلاعات ECU و کدهای خطا…"
        }
    }

    // MARK: - Codes

    public func readCodes(silent: Bool = false) {
        guard case .connected = state else {
            codesError = "ارتباط با دانگل برقرار نیست."
            return
        }
        if !silent { codesLoading = true }
        codesError = nil
        let generation = sessionGeneration
        client.readAllCodes { [weak self] report, error in
            guard let self = self, self.sessionGeneration == generation else { return }
            self.codesLoading = false
            if let error = error {
                self.codesError = error
                return
            }
            if let report = report {
                self.report = report
                self.lastCodesRead = Date()
            }
            self.client.readFreezeFrame { [weak self] frame in
                guard let self = self, self.sessionGeneration == generation else { return }
                self.freezeFrame = frame
            }
            self.client.refreshReadiness { [weak self] r in
                guard let self = self, self.sessionGeneration == generation else { return }
                if let r = r { self.readiness = r }
            }
        }
    }

    public func clearCodes() {
        guard case .connected = state, !clearing else { return }
        clearing = true
        codesError = nil
        let generation = sessionGeneration
        client.clearCodes { [weak self] ok, message in
            guard let self = self, self.sessionGeneration == generation else { return }
            self.clearing = false
            if ok {
                self.freezeFrame = nil
                self.readCodes(silent: true)
            } else {
                self.codesError = message
            }
        }
    }

    public func resetSavedProtocol() {
        client.clearSavedProtocol()
    }

    public var trafficLog: String {
        client.trafficLog
    }

    public func verdict() -> String {
        let log = client.trafficLog
        if log.contains("خطای اتصال") { return "اتصال ناموفق" }
        if state == .connected {
            let codes = (report?.stored.count ?? 0) + (report?.pending.count ?? 0)
            return codes > 0 ? "اتصال برقرار است؛ کد خطا نیاز به بررسی دارد" : "اتصال سالم است"
        }
        if case .connecting = state { return "در حال اتصال…" }
        return "آماده اتصال"
    }
}
