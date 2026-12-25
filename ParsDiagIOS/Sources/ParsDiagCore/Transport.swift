import Foundation

public enum TransportError: LocalizedError {
    case notConnected
    case openFailed(String)
    case writeFailed(String)
    case closed

    public var errorDescription: String? {
        switch self {
        case .notConnected: return "not_connected"
        case .openFailed(let m): return m
        case .writeFailed(let m): return m
        case .closed: return "closed"
        }
    }
}

/// Byte-stream link to an ELM327 adapter (Bluetooth SPP, BLE, USB serial or the simulator).
public protocol Elm327Transport: AnyObject {
    var displayName: String { get }
    var detail: String { get }
    /// Called on an arbitrary queue whenever bytes arrive from the adapter.
    var onData: ((Data) -> Void)? { get set }
    /// Called when the link drops unexpectedly.
    var onClosed: ((Error?) -> Void)? { get set }
    func open(completion: @escaping (Result<Void, Error>) -> Void)
    func close()
    func write(_ data: Data) throws
}
