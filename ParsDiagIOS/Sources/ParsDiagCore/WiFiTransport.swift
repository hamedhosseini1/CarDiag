import Foundation
import Network

/// Raw TCP transport for ELM327 WiFi adapters (e.g. "WiFi_OBDII", "V-LINK", "OBDII-WiFi").
/// The adapter exposes a plain TCP socket; the default port is 35000 (some clones use 35000/23/2000).
/// Works on iOS 16+ and macOS 13+ so it can be compile- and unit-checked on the Mac build machine.
public final class WiFiTransport: Elm327Transport {

    public let displayName: String
    public let detail: String
    public var onData: ((Data) -> Void)?
    public var onClosed: ((Error?) -> Void)?

    public let host: String
    public let port: UInt16

    private let queue = DispatchQueue(label: "com.parsdiag.wifi")
    private var connection: NWConnection?
    private var openCompletion: ((Result<Void, Error>) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var finished = false
    private var isOpen = false

    public init(host: String, port: UInt16 = 35000) {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPort: UInt16 = port == 0 ? 35000 : port
        self.host = clean
        self.port = resolvedPort
        self.displayName = "دانگل WiFi (\(clean))"
        self.detail = "WiFi • \(clean):\(resolvedPort)"
    }

    // MARK: - Elm327Transport

    public func open(completion: @escaping (Result<Void, Error>) -> Void) {
        openCompletion = completion
        finished = false
        guard !host.isEmpty else {
            finish(.failure(TransportError.openFailed("آدرس IP یا نام میزبان دانگل WiFi را وارد کنید (مثلاً 192.168.0.10).")))
            return
        }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            finish(.failure(TransportError.openFailed("شماره پورت WiFi نامعتبر است.")))
            return
        }

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                guard !self.finished else { return }
                self.isOpen = true
                self.startReceive()
                self.finish(.success(()))
            case .failed(let error):
                if self.isOpen {
                    self.isOpen = false
                    self.onClosed?(error)
                } else {
                    self.finish(.failure(TransportError.openFailed("اتصال به دانگل WiFi (\(self.host):\(self.port)) برقرار نشد: \(self.describe(error))")))
                }
            case .waiting(let error):
                // Wrong network / refused port: fail fast with an actionable Persian message
                // instead of hanging until the timeout.
                if self.isOpen {
                    self.isOpen = false
                    self.onClosed?(error)
                } else {
                    self.finish(.failure(TransportError.openFailed("دانگل WiFi در \(self.host):\(self.port) پاسخ نداد (\(self.describe(error))). بررسی کنید به هات‌اسپات WiFi دانگل وصل هستید و آدرس IP درست است.")))
                }
            case .cancelled:
                if self.isOpen {
                    self.isOpen = false
                    self.onClosed?(nil)
                }
            default:
                break
            }
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.finished else { return }
            self.finish(.failure(TransportError.openFailed("اتصال WiFi به \(self.host):\(self.port) زمان‌بر شد. بررسی کنید به هات‌اسپات دانگل وصل هستید و دانگل روشن است.")))
        }
        timeoutWork = work
        queue.asyncAfter(deadline: .now() + 12, execute: work)
        conn.start(queue: queue)
    }

    public func close() {
        let wasOpen = isOpen
        isOpen = false
        timeoutWork?.cancel()
        timeoutWork = nil
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        if wasOpen, let c = onClosed {
            c(nil)
        }
        onClosed = nil
        onData = nil
    }

    public func write(_ data: Data) throws {
        guard isOpen, let conn = connection else { throw TransportError.notConnected }
        conn.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let self = self, let error = error, self.isOpen else { return }
            self.isOpen = false
            self.onClosed?(error)
        })
    }

    // MARK: - Internals

    private func startReceive() {
        guard let conn = connection else { return }
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.onData?(data)
            }
            if let error = error {
                if self.isOpen {
                    self.isOpen = false
                    self.onClosed?(error)
                }
                return
            }
            if isComplete {
                if self.isOpen {
                    self.isOpen = false
                    self.onClosed?(nil)
                }
                return
            }
            if self.isOpen {
                self.startReceive()
            }
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        timeoutWork?.cancel()
        timeoutWork = nil
        let c = openCompletion
        openCompletion = nil
        if case .failure = result {
            connection?.stateUpdateHandler = nil
            connection?.cancel()
            connection = nil
        }
        DispatchQueue.main.async { c?(result) }
    }

    private func describe(_ error: NWError) -> String {
        switch error {
        case .posix(let code):
            switch code {
            case .ECONNREFUSED: return "پورت بسته است"
            case .EHOSTUNREACH, .ENETUNREACH: return "شبکه در دسترس نیست"
            case .ETIMEDOUT: return "مهلت تمام شد"
            default: return "خطای شبکه \(code.rawValue)"
            }
        case .dns:
            return "نام میزبان پیدا نشد"
        default:
            return "\(error)"
        }
    }
}
