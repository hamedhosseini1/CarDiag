import Foundation
import CoreBluetooth

public struct BLEDeviceInfo: Identifiable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let peripheral: CBPeripheral
    public var detail: String { "BLE • \(rssi) dBm" }
}

/// Scans for Bluetooth Low Energy OBD-II adapters (ELM327 BLE clones usually expose FFE0/FFE1 or FFF0/FFF1).
public final class BluetoothLEScanner: NSObject, CBCentralManagerDelegate {

    public var onDevices: (([BLEDeviceInfo]) -> Void)?
    public var onState: ((CBManagerState) -> Void)?

    private var central: CBCentralManager?
    private var devices: [UUID: BLEDeviceInfo] = [:]
    private var order: [UUID] = []
    private var wantedScan = false

    private static let knownServiceUUIDs: Set<String> = ["FFE0", "FFF0", "18F0", "FF00", "FF10", "FFE5"]
    private static let nameKeywords = ["OBD", "ELM", "V-LINK", "VLINK", "VEEPEAK", "LELINK", "KONNWEI", "IOS-VLINK", "OBDII", "CARISTA"]

    public func start() {
        wantedScan = true
        if central == nil {
            // The delegate callback tells us when the radio is ready.
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: true])
        } else if central?.state == .poweredOn {
            beginScan()
        }
    }

    public func stop() {
        wantedScan = false
        central?.stopScan()
    }

    public func rescan() {
        devices.removeAll()
        order.removeAll()
        onDevices?([])
        if central?.state == .poweredOn {
            central?.stopScan()
            beginScan()
        } else {
            start()
        }
    }

    private func beginScan() {
        guard let central = central, central.state == .poweredOn, !central.isScanning else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onState?(central.state)
        if central.state == .poweredOn, wantedScan {
            beginScan()
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        guard !name.isEmpty else { return }
        let advServices = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let serviceMatch = advServices.contains { BluetoothLEScanner.knownServiceUUIDs.contains($0.uuidString.uppercased()) }
        let upper = name.uppercased()
        let nameMatch = BluetoothLEScanner.nameKeywords.contains { upper.contains($0) }
        guard serviceMatch || nameMatch else { return }

        let info = BLEDeviceInfo(id: peripheral.identifier, name: name, rssi: RSSI.intValue, peripheral: peripheral)
        if devices[peripheral.identifier] == nil {
            order.append(peripheral.identifier)
        }
        devices[peripheral.identifier] = info
        onDevices?(order.compactMap { devices[$0] })
    }
}

/// GATT-based transport for BLE ELM327 adapters.
public final class BluetoothLETransport: NSObject, Elm327Transport {

    public let displayName: String
    public let detail: String
    public var onData: ((Data) -> Void)?
    public var onClosed: ((Error?) -> Void)?

    private var peripheral: CBPeripheral?
    private let peripheralID: UUID?
    private var central: CBCentralManager?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var openCompletion: ((Result<Void, Error>) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var finished = false
    private var isOpen = false
    private var writeType: CBCharacteristicWriteType = .withoutResponse
    private var pendingServices = 0

    private static let preferredChars = ["FFE1", "FFF1", "FFF2", "2AF0", "FFE2", "FFF3"]

    public init(peripheral: CBPeripheral) {
        self.peripheral = peripheral
        self.peripheralID = peripheral.identifier
        self.displayName = peripheral.name ?? "دانگل BLE"
        self.detail = "BLE"
        super.init()
    }

    /// Connects to an already known BLE dongle by its CoreBluetooth identifier
    /// (used for the "quick connect to last dongle" shortcut).
    public init(identifier: UUID, name: String) {
        self.peripheral = nil
        self.peripheralID = identifier
        self.displayName = name.isEmpty ? "دانگل BLE" : name
        self.detail = "BLE"
        super.init()
    }

    public func open(completion: @escaping (Result<Void, Error>) -> Void) {
        openCompletion = completion
        finished = false
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: true])
        let work = DispatchWorkItem { [weak self] in
            self?.finish(.failure(TransportError.openFailed("اتصال به دانگل BLE زمان‌بر شد. دوباره تلاش کنید.")))
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: work)
    }

    public func close() {
        let wasOpen = isOpen
        isOpen = false
        timeoutWork?.cancel()
        timeoutWork = nil
        if let p = peripheral, p.state != .disconnected {
            central?.cancelPeripheralConnection(p)
        }
        central?.delegate = nil
        central = nil
        peripheral?.delegate = nil
        writeChar = nil
        notifyChar = nil
        if wasOpen, let c = onClosed {
            DispatchQueue.main.async { c(nil) }
        }
        onClosed = nil
    }

    public func write(_ data: Data) throws {
        guard let ch = writeChar, isOpen, let p = peripheral else { throw TransportError.notConnected }
        p.writeValue(data, for: ch, type: writeType)
    }

    private func finish(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        timeoutWork?.cancel()
        timeoutWork = nil
        let c = openCompletion
        openCompletion = nil
        if case .failure = result {
            if let p = peripheral, p.state != .disconnected {
                central?.cancelPeripheralConnection(p)
            }
        }
        DispatchQueue.main.async { c?(result) }
    }
}

extension BluetoothLETransport: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if peripheral == nil, let id = peripheralID {
                peripheral = central.retrievePeripherals(withIdentifiers: [id]).first
            }
            guard let target = peripheral else {
                finish(.failure(TransportError.openFailed("دانگل BLE ذخیره‌شده در دسترس نیست. مطمئن شوید دانگل روشن و نزدیک است و دوباره تلاش کنید.")))
                return
            }
            target.delegate = self
            central.connect(target, options: nil)
        case .poweredOff:
            #if os(iOS)
            finish(.failure(TransportError.openFailed("بلوتوث خاموش است. از مرکز کنترل یا تنظیمات آن را روشن کنید و دوباره تلاش کنید.")))
            #else
            finish(.failure(TransportError.openFailed("بلوتوث مک خاموش است. آن را روشن کنید و دوباره تلاش کنید.")))
            #endif
        case .unauthorized:
            #if os(iOS)
            finish(.failure(TransportError.openFailed("اجازه استفاده از بلوتوث داده نشده است. در Settings → ParsDiag گزینه Bluetooth را روشن کنید.")))
            #else
            finish(.failure(TransportError.openFailed("اجازه استفاده از بلوتوث داده نشده است. در System Settings → Privacy & Security → Bluetooth اجازه دهید.")))
            #endif
        case .unsupported:
            #if os(iOS)
            finish(.failure(TransportError.openFailed("این دستگاه از Bluetooth LE پشتیبانی نمی‌کند.")))
            #else
            finish(.failure(TransportError.openFailed("این مک از Bluetooth LE پشتیبانی نمی‌کند.")))
            #endif
        default:
            break
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finish(.failure(TransportError.openFailed("اتصال به دانگل BLE برقرار نشد: \(error?.localizedDescription ?? "خطای نامشخص")")))
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard isOpen else { return }
        isOpen = false
        onClosed?(error)
    }
}

extension BluetoothLETransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            finish(.failure(TransportError.openFailed("خواندن سرویس‌های دانگل BLE ممکن نشد: \(error.localizedDescription)")))
            return
        }
        let services = peripheral.services ?? []
        if services.isEmpty {
            finish(.failure(TransportError.openFailed("هیچ سرویسی روی دانگل BLE پیدا نشد.")))
            return
        }
        pendingServices = services.count
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        pendingServices -= 1
        for ch in service.characteristics ?? [] {
            let props = ch.properties
            if notifyChar == nil, props.contains(.notify) || props.contains(.indicate) {
                notifyChar = ch
            }
            if writeChar == nil, props.contains(.writeWithoutResponse) || props.contains(.write) {
                writeChar = ch
                writeType = props.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            }
        }
        // Prefer the well-known ELM327 BLE characteristic pair (FFE1 / FFF1) when several exist.
        let all = (peripheral.services ?? []).flatMap { $0.characteristics ?? [] }
        for uuid in BluetoothLETransport.preferredChars {
            if let match = all.first(where: { $0.uuid.uuidString.uppercased() == uuid }) {
                let props = match.properties
                if props.contains(.notify) || props.contains(.indicate) {
                    if notifyChar !== match { notifyChar = match }
                    if writeChar == nil, props.contains(.write) || props.contains(.writeWithoutResponse) {
                        writeChar = match
                        writeType = props.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
                    }
                }
            }
        }
        guard let notify = notifyChar, writeChar != nil else {
            if pendingServices <= 0 {
                finish(.failure(TransportError.openFailed("دانگل BLE سرویس مناسب ELM327 ندارد (ویژگی نوشتن/اعلان پیدا نشد).")))
            }
            return
        }
        guard !finished else { return }
        peripheral.setNotifyValue(true, for: notify)
        isOpen = true
        finish(.success(()))
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let data = characteristic.value, !data.isEmpty {
            onData?(data)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error, !finished {
            finish(.failure(TransportError.openFailed("فعال‌سازی دریافت داده از دانگل BLE ممکن نشد: \(error.localizedDescription)")))
        }
    }
}
