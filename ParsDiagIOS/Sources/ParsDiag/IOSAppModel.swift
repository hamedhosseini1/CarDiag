import Foundation
import SwiftUI
import Combine

/// Observable application state for the iOS app. Bridges the shared ELM327 client
/// (callbacks on the main queue) to SwiftUI views: BLE and WiFi dongles, demo mode,
/// trip computer, code reader and the diagnostic log. No macOS-only frameworks here.
@MainActor
public final class IOSAppModel: ObservableObject {

    public enum ConnectionState: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    public enum Tab: String, CaseIterable, Identifiable {
        case dashboard
        case codes
        case diagnostics
        case settings

        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .dashboard: return "داشبورد"
            case .codes: return "کدهای خطا"
            case .diagnostics: return "لاگ تشخیصی"
            case .settings: return "تنظیمات"
            }
        }
        public var icon: String {
            switch self {
            case .dashboard: return "gauge"
            case .codes: return "exclamationmark.triangle.fill"
            case .diagnostics: return "terminal.fill"
            case .settings: return "gearshape.fill"
            }
        }
    }

    // MARK: Published state

    @Published public var state: ConnectionState = .idle
    @Published public var values: [Int: Double] = [:]
    @Published public var history: [Int: [LiveSample]] = [:]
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
    @Published public var logTick = 0
    @Published public var connectSeconds = 0

    // Trip computer
    @Published public var tripDistanceKm: Double = 0
    @Published public var tripFuelLiters: Double = 0
    @Published public var tripTime: TimeInterval = 0
    @Published public var tripMovingTime: TimeInterval = 0
    @Published public var fuelRateLph: Double = 0

    public let client = Elm327Client()
    public let dtcBank: DtcBank

    private var ticker: Timer?
    private var connectTicker: Timer?
    private var tripStart = Date()
    private var lastIntegration = Date()
    private var activeTransport: Elm327Transport?
    private var lastRequest: ConnectionRequest?

    private static let maxHistory = 90
    private static let lastDeviceKey = "cd_last_device"
    public static let wifiHostKey = "cd_wifi_host"
    public static let wifiPortKey = "cd_wifi_port"

    public init() {
        let bank = AppResources.loadDtcBank()
        self.dtcBank = bank
        let savedWindow = UserDefaults.standard.integer(forKey: "cd_chart_window")
        self.chartWindow = savedWindow > 0 ? savedWindow : 60
        wireClient()
    }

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
            // Read stored/pending/permanent codes, freeze frame and readiness right after
            // connecting, so the dashboard status card is populated immediately.
            self.readCodes(silent: true)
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
            self.state = .failed(message)
        }
    }

    // MARK: - Connection requests

    private enum ConnectionRequest {
        case demo
        case ble(BLEDeviceInfo)
        case savedBLE(id: UUID, name: String)
        case wifi(host: String, port: UInt16)
    }

    public func connectDemo() {
        isDemo = true
        adapterName = "ELM327 v2.1 (نمایشی)"
        deviceName = "حالت نمایشی"
        deviceDetail = "خودروی شبیه‌سازی‌شده — بدون نیاز به دانگل"
        saveLastDevice(kind: "demo", name: "حالت نمایشی", identifier: "demo", port: nil)
        begin(transport: SimulatorTransport(), request: .demo)
    }

    public func connectBLE(_ info: BLEDeviceInfo) {
        isDemo = false
        deviceName = info.name
        deviceDetail = info.detail
        saveLastDevice(kind: "ble", name: info.name, identifier: info.id.uuidString, port: nil)
        begin(transport: BluetoothLETransport(peripheral: info.peripheral), request: .ble(info))
    }

    /// Connects to a previously used BLE dongle using only its CoreBluetooth identifier.
    public func connectBLE(identifier: UUID, name: String) {
        isDemo = false
        deviceName = name.isEmpty ? "دانگل BLE" : name
        deviceDetail = "BLE"
        saveLastDevice(kind: "ble", name: deviceName, identifier: identifier.uuidString, port: nil)
        begin(transport: BluetoothLETransport(identifier: identifier, name: deviceName), request: .savedBLE(id: identifier, name: deviceName))
    }

    public func connectWiFi(host: String, port: UInt16) {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            isDemo = false
            deviceName = "دانگل WiFi"
            state = .failed("آدرس IP یا نام میزبان دانگل WiFi را وارد کنید (مثلاً 192.168.0.10).")
            return
        }
        let resolvedPort: UInt16 = port == 0 ? 35000 : port
        isDemo = false
        deviceName = "دانگل WiFi (\(clean))"
        deviceDetail = "WiFi • \(clean):\(resolvedPort)"
        UserDefaults.standard.set(clean, forKey: IOSAppModel.wifiHostKey)
        UserDefaults.standard.set(String(resolvedPort), forKey: IOSAppModel.wifiPortKey)
        saveLastDevice(kind: "wifi", name: deviceName, identifier: clean, port: Int(resolvedPort))
        begin(transport: WiFiTransport(host: clean, port: resolvedPort), request: .wifi(host: clean, port: resolvedPort))
    }

    /// Quick-connect to the last used dongle (BLE by identifier, WiFi by IP/port or demo).
    public func connectSaved() {
        guard let saved = savedDevice else { return }
        switch saved.kind {
        case "demo":
            connectDemo()
        case "ble":
            if let id = UUID(uuidString: saved.identifier) {
                connectBLE(identifier: id, name: saved.name)
            } else {
                isDemo = false
                deviceName = saved.name
                state = .failed("شناسه دانگل BLE ذخیره‌شده معتبر نیست. لطفاً دانگل را دوباره از فهرست انتخاب کنید.")
            }
        case "wifi":
            let rawPort = saved.port ?? 35000
            let port: UInt16 = (rawPort > 0 && rawPort <= 65535) ? UInt16(rawPort) : 35000
            connectWiFi(host: saved.identifier, port: port)
        default:
            break
        }
    }

    private func begin(transport: Elm327Transport, request: ConnectionRequest) {
        activeTransport = transport
        lastRequest = request
        clearSessionData()
        state = .connecting
        connectSeconds = 0
        startConnectTicker()
        client.connect(transport: transport, requestedPids: PidCatalog.requestedPids)
    }

    public func cancelConnect() {
        client.cancelConnect()
        stopConnectTicker()
        activeTransport = nil
        lastRequest = nil
        state = .idle
    }

    public func disconnect() {
        client.disconnect()
        stopTicker()
        stopConnectTicker()
        state = .idle
        activeTransport = nil
        lastRequest = nil
    }

    public func retryLastConnection() {
        guard case .failed = state else { return }
        guard let request = lastRequest else {
            if savedDevice != nil { connectSaved() }
            return
        }
        switch request {
        case .demo:
            connectDemo()
        case .ble(let info):
            connectBLE(info)
        case .savedBLE(let id, let name):
            connectBLE(identifier: id, name: name)
        case .wifi(let host, let port):
            connectWiFi(host: host, port: port)
        }
    }

    private func clearSessionData() {
        values = [:]
        history = [:]
        supported = []
        protocolName = ""
        vin = ""
        readiness = nil
        report = nil
        freezeFrame = nil
        codesError = nil
        lastCodesRead = nil
        fuelRateLph = 0
        resetTrip()
    }

    private func resetTrip() {
        tripDistanceKm = 0
        tripFuelLiters = 0
        tripTime = 0
        tripMovingTime = 0
        tripStart = Date()
        lastIntegration = Date()
    }

    // MARK: - Saved device (UserDefaults JSON `cd_last_device`)

    public struct SavedDevice: Codable, Equatable {
        public var kind: String
        public var name: String
        public var identifier: String
        public var port: Int?

        public init(kind: String, name: String, identifier: String, port: Int? = nil) {
            self.kind = kind
            self.name = name
            self.identifier = identifier
            self.port = port
        }

        public var kindLabel: String {
            switch kind {
            case "ble": return "دانگل BLE"
            case "wifi": return "دانگل WiFi"
            case "demo": return "حالت نمایشی"
            default: return "دانگل"
            }
        }

        public var icon: String {
            switch kind {
            case "ble": return "dot.radiowaves.left.and.right"
            case "wifi": return "wifi"
            case "demo": return "play.circle.fill"
            default: return "antenna.radiowaves.left.and.right"
            }
        }
    }

    public var savedDevice: SavedDevice? {
        guard let data = UserDefaults.standard.data(forKey: IOSAppModel.lastDeviceKey) else { return nil }
        return try? JSONDecoder().decode(SavedDevice.self, from: data)
    }

    private func saveLastDevice(kind: String, name: String, identifier: String, port: Int?) {
        let d = SavedDevice(kind: kind, name: name, identifier: identifier, port: port)
        if let data = try? JSONEncoder().encode(d) {
            UserDefaults.standard.set(data, forKey: IOSAppModel.lastDeviceKey)
        }
    }

    // MARK: - Live values

    private func ingest(pid: Int, value: Double) {
        let now = Date()
        values[pid] = value
        if pid == 0x0C || pid == 0x0D || pid == 0x05 || pid == 0x04 || pid == 0x11 || pid == 0x0B || pid == PID_BATTERY_VOLTAGE {
            var arr = history[pid] ?? []
            arr.append(LiveSample(time: now, value: value))
            if arr.count > IOSAppModel.maxHistory {
                arr.removeFirst(arr.count - IOSAppModel.maxHistory)
            }
            history[pid] = arr
        }
        // Fuel rate: direct PID 0x5E, otherwise derived from MAF (0x10) like the Android app.
        if pid == 0x5E {
            fuelRateLph = value
        } else if pid == 0x10 {
            if !supported.contains(0x5E) {
                fuelRateLph = value * 0.3287
            }
        }
        if pid == 0x0D || pid == 0x5E || pid == 0x10 {
            integrateTrip(now: now)
        }
    }

    private func integrateTrip(now: Date) {
        let dt = max(0, min(now.timeIntervalSince(lastIntegration), 3.0))
        lastIntegration = now
        let speed = values[0x0D] ?? 0
        if speed > 0.5 {
            tripDistanceKm += speed * dt / 3600.0
            tripMovingTime += dt
        }
        tripFuelLiters += fuelRateLph * dt / 3600.0
    }

    public var fuelPer100: Double? {
        guard tripDistanceKm > 0.05, tripFuelLiters > 0 else { return nil }
        return tripFuelLiters / tripDistanceKm * 100.0
    }

    public var averageSpeed: Double {
        guard tripMovingTime > 1 else { return 0 }
        return tripDistanceKm / (tripMovingTime / 3600.0)
    }

    // MARK: - Timers

    private func startTicker() {
        stopTicker()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in
                model.tripTime = Date().timeIntervalSince(model.tripStart)
                model.logTick &+= 1
            }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func startConnectTicker() {
        stopConnectTicker()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in
                if case .connecting = model.state {
                    model.connectSeconds += 1
                    model.logTick &+= 1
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
        client.readAllCodes { [weak self] report, error in
            guard let self = self else { return }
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
                self?.freezeFrame = frame
            }
            self.client.refreshReadiness { [weak self] r in
                if let r = r { self?.readiness = r }
            }
        }
    }

    public func clearCodes() {
        guard case .connected = state, !clearing else { return }
        clearing = true
        codesError = nil
        client.clearCodes { [weak self] ok, message in
            guard let self = self else { return }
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
        _ = logTick
        return client.trafficLog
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
