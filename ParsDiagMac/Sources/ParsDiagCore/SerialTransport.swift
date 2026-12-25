import Foundation
import Darwin

public struct SerialDeviceInfo: Identifiable, Hashable {
    public let path: String
    public let name: String
    public var id: String { path }
}

/// USB / virtual serial ELM327 adapters exposed under /dev/cu.*.
public final class SerialTransport: Elm327Transport {

    public let path: String
    public var displayName: String { (path as NSString).lastPathComponent }
    public var detail: String { "سریال USB" }

    public var onData: ((Data) -> Void)?
    public var onClosed: ((Error?) -> Void)?

    private var fd: Int32 = -1
    private var readSource: DispatchSourceRead?
    private let queue = DispatchQueue(label: "com.parsdiag.serial")
    private var isOpen = false

    public init(path: String) {
        self.path = path
    }

    public static func availableDevices() -> [SerialDeviceInfo] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return names
            .filter { $0.hasPrefix("cu.") && !$0.contains("Bluetooth-Incoming-Port") && !$0.contains("debug-console") }
            .sorted()
            .map { SerialDeviceInfo(path: "/dev/" + $0, name: String($0.dropFirst(3))) }
    }

    public func open(completion: @escaping (Result<Void, Error>) -> Void) {
        let descriptor = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard descriptor >= 0 else {
            DispatchQueue.main.async {
                completion(.failure(TransportError.openFailed("باز کردن پورت \(self.path) ممکن نشد. دسترسی به پورت سریال را بررسی کنید.")))
            }
            return
        }
        var options = termios()
        tcgetattr(descriptor, &options)
        cfmakeraw(&options)
        cfsetspeed(&options, speed_t(B38400))
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        options.c_cflag &= ~tcflag_t(CRTSCTS)
        tcsetattr(descriptor, TCSANOW, &options)
        tcflush(descriptor, TCIOFLUSH)
        fd = descriptor

        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            var buffer = [UInt8](repeating: 0, count: 1024)
            let n = Darwin.read(self.fd, &buffer, buffer.count)
            if n > 0 {
                self.onData?(Data(buffer[0..<n]))
            } else if n == 0 || (n < 0 && errno != EAGAIN && errno != EWOULDBLOCK) {
                self.handleClosed()
            }
        }
        source.setCancelHandler { [weak self] in
            guard let self = self, self.fd >= 0 else { return }
            Darwin.close(self.fd)
            self.fd = -1
        }
        readSource = source
        isOpen = true
        source.resume()
        DispatchQueue.main.async { completion(.success(())) }
    }

    public func close() {
        isOpen = false
        readSource?.cancel()
        readSource = nil
    }

    public func write(_ data: Data) throws {
        guard isOpen, fd >= 0 else { throw TransportError.notConnected }
        var written = 0
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while written < data.count {
                let n = Darwin.write(fd, base.advanced(by: written), data.count - written)
                if n > 0 {
                    written += n
                } else if n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) {
                    usleep(2000)
                } else {
                    throw TransportError.writeFailed("نوشتن روی پورت سریال ناموفق بود.")
                }
            }
        }
    }

    private func handleClosed() {
        guard isOpen else { return }
        isOpen = false
        readSource?.cancel()
        readSource = nil
        DispatchQueue.main.async { [weak self] in self?.onClosed?(nil) }
    }
}
