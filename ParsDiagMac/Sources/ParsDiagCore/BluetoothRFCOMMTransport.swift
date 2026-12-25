import Foundation
import IOBluetooth

/// Classic Bluetooth (SPP / RFCOMM) transport for ELM327 dongles such as "OBDII".
/// The dongle must be paired in System Settings → Bluetooth first; the app then looks up
/// the Serial Port Profile (0x1101) channel via SDP and opens an RFCOMM channel.
public final class BluetoothRFCOMMTransport: NSObject, Elm327Transport, IOBluetoothRFCOMMChannelDelegate {

    public let device: IOBluetoothDevice
    public var displayName: String { device.name ?? "دستگاه بلوتوث" }
    public var detail: String { device.addressString ?? "" }

    public var onData: ((Data) -> Void)?
    public var onClosed: ((Error?) -> Void)?

    private var channel: IOBluetoothRFCOMMChannel?
    private var openCompletion: ((Result<Void, Error>) -> Void)?
    private var sdpDone = false
    private var finishedOpen = false
    private var isOpen = false
    private var channelID: BluetoothRFCOMMChannelID = 0
    private var timeoutWork: DispatchWorkItem?

    private static let sppUUID = IOBluetoothSDPUUID(uuid16: 0x1101)
    private static let channelKeyPrefix = "cd_rfcomm_channel_"

    public init(device: IOBluetoothDevice) {
        self.device = device
        super.init()
    }

    /// Paired classic Bluetooth devices (the dongle shows up here after pairing in System Settings).
    public static func pairedDevices() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
    }

    public static func bluetoothPoweredOn() -> Bool {
        guard let controller = IOBluetoothHostController.default() else { return false }
        return controller.powerState == kBluetoothHCIPowerStateON
    }

    // MARK: - Elm327Transport

    public func open(completion: @escaping (Result<Void, Error>) -> Void) {
        openCompletion = completion
        finishedOpen = false
        sdpDone = false
        isOpen = false

        if let cached = UserDefaults.standard.object(forKey: BluetoothRFCOMMTransport.channelKeyPrefix + (device.addressString ?? "")) as? Int, cached > 0 {
            channelID = BluetoothRFCOMMChannelID(cached)
            beginOpen()
            return
        }

        // Look up the SPP channel via SDP (also establishes the baseband link).
        let status = device.performSDPQuery(self)
        if status != kIOReturnSuccess {
            sdpDone = true
            beginOpen()
            return
        }
        // Never hang on SDP: fall back to the SPP lookup / default channel after 6 seconds.
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.sdpDone else { return }
            self.sdpDone = true
            self.beginOpen()
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    public func close() {
        timeoutWork?.cancel()
        timeoutWork = nil
        let wasOpen = isOpen
        isOpen = false
        if let ch = channel {
            ch.setDelegate(nil)
            ch.close()
        }
        channel = nil
        if wasOpen, let c = onClosed {
            // Report closure asynchronously so callers can finish cleanup first.
            DispatchQueue.main.async { c(nil) }
        }
        onClosed = nil
    }

    public func write(_ data: Data) throws {
        guard let ch = channel, isOpen else { throw TransportError.notConnected }
        let result: IOReturn = data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return kIOReturnBadArgument }
            return ch.writeSync(UnsafeMutableRawPointer(mutating: base), length: UInt16(data.count))
        }
        if result != kIOReturnSuccess {
            throw TransportError.writeFailed("RFCOMM write failed (\(result))")
        }
    }

    // MARK: - SDP + channel

    @objc public func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        guard !sdpDone else { return }
        sdpDone = true
        timeoutWork?.cancel()
        timeoutWork = nil
        beginOpen()
    }

    private func beginOpen() {
        let address = device.addressString ?? ""
        if channelID == 0 {
            if let record = device.getServiceRecord(for: BluetoothRFCOMMTransport.sppUUID) {
                var cid: BluetoothRFCOMMChannelID = 0
                if record.getRFCOMMChannelID(&cid) == kIOReturnSuccess, cid > 0 {
                    channelID = cid
                }
            }
        }
        if channelID == 0 {
            // Most ELM327 adapters expose SPP on channel 1.
            channelID = 1
        }
        UserDefaults.standard.set(Int(channelID), forKey: BluetoothRFCOMMTransport.channelKeyPrefix + address)

        var newChannel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&newChannel, withChannelID: channelID, delegate: self)
        if status != kIOReturnSuccess || newChannel == nil {
            finishOpen(.failure(TransportError.openFailed("باز کردن کانال RFCOMM ممکن نشد (کد \(status)). مطمئن شوید دانگل جفت شده و روشن است.")))
            return
        }
        channel = newChannel
        channel?.setDelegate(self)

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.finishedOpen else { return }
            self.finishOpen(.failure(TransportError.openFailed("اتصال به دانگل بلوتوثی زمان‌بر شد. دانگل را نزدیک مک قرار دهید، دوباره جفت کنید و تلاش کنید.")))
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: work)
    }

    private func finishOpen(_ result: Result<Void, Error>) {
        guard !finishedOpen else { return }
        finishedOpen = true
        timeoutWork?.cancel()
        timeoutWork = nil
        let c = openCompletion
        openCompletion = nil
        if case .failure = result {
            channel?.setDelegate(nil)
            channel?.close()
            channel = nil
        }
        DispatchQueue.main.async { c?(result) }
    }

    // MARK: - IOBluetoothRFCOMMChannelDelegate

    public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        if error == kIOReturnSuccess {
            isOpen = true
            finishOpen(.success(()))
        } else {
            // Cached channel may be stale; forget it so the next attempt performs SDP again.
            if let address = device.addressString {
                UserDefaults.standard.removeObject(forKey: BluetoothRFCOMMTransport.channelKeyPrefix + address)
            }
            finishOpen(.failure(TransportError.openFailed("اتصال به دانگل بلوتوثی برقرار نشد (کد \(error)). یک‌بار دانگل را از تنظیمات بلوتوث مک حذف و دوباره جفت کنید.")))
        }
    }

    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard dataLength > 0, let ptr = dataPointer else { return }
        let data = Data(bytes: ptr, count: dataLength)
        onData?(data)
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        guard isOpen else { return }
        isOpen = false
        channel = nil
        onClosed?(nil)
    }
}
