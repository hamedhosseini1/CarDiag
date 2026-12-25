import Foundation

// Lightweight test runner (no XCTest needed, so it also runs with Command Line Tools only).
// Compile with:
//   swiftc Sources/ParsDiagCore/*.swift Tests/TestMain.swift -o build/ParsDiagCoreTests

var failures = 0
var passed = 0

func expect(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        failures += 1
        print("  ✗ line \(line): \(message)")
    }
}

func expectEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", line: Int = #line) {
    if a != b {
        failures += 1
        print("  ✗ line \(line): \(message) — got \(a), expected \(b)")
    }
}

func test(_ name: String, _ body: () -> Void) {
    let before = failures
    body()
    if failures == before {
        passed += 1
        print("PASS  \(name)")
    } else {
        print("FAIL  \(name)")
    }
}

@discardableResult
func pump(until condition: () -> Bool, timeout: TimeInterval = 20) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    return condition()
}

func pump(_ seconds: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

/// Wraps a transport to record outgoing commands and optionally swallow one command
/// (simulating an ECU that advertises a PID but never answers it).
final class ProbeTransport: Elm327Transport {
    let inner: Elm327Transport
    let dropCommand: String
    let displayName = "probe"
    let detail = "test"
    var onData: ((Data) -> Void)?
    var onClosed: ((Error?) -> Void)?
    private let lock = NSLock()
    private var log: [(cmd: String, time: Date)] = []

    init(wrapping inner: Elm327Transport, dropCommand: String = "") {
        self.inner = inner
        self.dropCommand = dropCommand
        inner.onData = { [weak self] data in self?.onData?(data) }
        inner.onClosed = { [weak self] err in self?.onClosed?(err) }
    }

    func open(completion: @escaping (Result<Void, Error>) -> Void) { inner.open(completion: completion) }
    func close() { inner.close() }

    func write(_ data: Data) throws {
        let raw = String(data: data, encoding: .ascii) ?? ""
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        log.append((cmd, Date()))
        lock.unlock()
        if !dropCommand.isEmpty && cmd == dropCommand { return }
        try inner.write(data)
    }

    func counts() -> [String: Int] {
        lock.lock()
        defer { lock.unlock() }
        var out: [String: Int] = [:]
        for entry in log { out[entry.cmd, default: 0] += 1 }
        return out
    }

    func lastTime(_ cmd: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return log.last(where: { $0.cmd == cmd })?.time
    }
}

// MARK: - Protocol tests

test("compact support response is parsed") {
    let data = Elm327Protocol.parseMode01("4100BE3FA813", pid: 0x00)
    expect(data != nil, "compact 0100 response must parse")
    expectEqual(data?.count, 4)
    expectEqual(data?[0], 0xBE)
    expectEqual(data?[1], 0x3F)
    expectEqual(data?[2], 0xA8)
    expectEqual(data?[3], 0x13)
    let supported = Elm327Protocol.parseSupported(data ?? [], base: 0x00)
    expect(supported.contains(0x0C), "0x0C supported")
    expect(supported.contains(0x0D), "0x0D supported")
    expect(!supported.contains(0x02), "0x02 not supported")
}

test("spaced support response with CAN header is parsed") {
    let data = Elm327Protocol.parseMode01("7E8 06 41 00 BE 3F A8 13", pid: 0x00)
    expect(data != nil, "must parse")
    expectEqual(data?.count, 4)
    expectEqual(data?[0], 0xBE)
}

test("compact live data response is parsed") {
    let rpm = Elm327Protocol.parseMode01("410C1AF8", pid: 0x0C)
    expect(rpm != nil, "must parse")
    expect(abs((Elm327Protocol.decodePid(0x0C, rpm) ?? 0) - 1726.0) < 0.001, "rpm = 1726")
}

test("compact DTC response is parsed") {
    expectEqual(Elm327Protocol.parseDtcResponse("4301330134"), ["P0133", "P0134"])
}

test("DTC response with header and length byte is parsed") {
    expectEqual(Elm327Protocol.parseDtcResponse("7E8 06 43 01 33 00 00 00"), ["P0133"])
}

test("NO DATA is not an error") {
    expectEqual(Elm327Protocol.parseDtcResponse("NO DATA"), [])
    expect(Elm327Protocol.parseMode01("NO DATA", pid: 0x00) == nil, "mode01 nil")
}

test("VIN parsers still work") {
    let canVin = "7E8 10 14 49 02 01 31 44 34\n"
        + "7E8 21 47 50 30 30 52 35 35\n"
        + "7E8 22 42 31 32 33 34 35 36"
    expectEqual(Elm327Protocol.parseVin(canVin), "1D4GP00R55B123456")

    let klineVin = "48 6B 10 49 02 01 31 44 34\n"
        + "48 6B 10 49 02 02 47 50 30 30 52\n"
        + "48 6B 10 49 02 03 35 35 42 31 32\n"
        + "48 6B 10 49 02 04 33 34 35 36"
    expectEqual(Elm327Protocol.parseVin(klineVin), "1D4GP00R55B123456")
}

test("multi-frame DTC response is parsed") {
    let codes = Elm327Protocol.parseDtcResponse(
        "0: 43 01 33 01 34 01 35 01\n1: 36 04 20 00 00 00 00 00")
    expectEqual(codes, ["P0133", "P0134", "P0135", "P0136", "P0420"])
}

test("readiness response is parsed") {
    let r = Elm327Protocol.parseReadiness("41 01 82 07 65 04")
    expect(r != nil, "must parse")
    expectEqual(r?.milOn, true)
    expectEqual(r?.dtcCount, 2)
    expectEqual(r?.ready, ["سیستم سوخت", "EGR"])
    expectEqual(r?.notReady, ["نقص احتراق (Misfire)", "اجزای جامع"])

    let off = Elm327Protocol.parseReadiness("41 01 00 07 65 00")
    expect(off != nil, "must parse")
    expectEqual(off?.milOn, false)
    expectEqual(off?.dtcCount, 0)
}

test("pending and permanent DTC responses are parsed") {
    expectEqual(Elm327Protocol.parseDtcResponse("47 01 33 01 34", modeByte: 0x47), ["P0133", "P0134"])
    expectEqual(Elm327Protocol.parseDtcResponse("7E8 06 4A 04 20 00 00 00", modeByte: 0x4A), ["P0420"])
}

test("freeze frame and new sensors are parsed") {
    let rpm = Elm327Protocol.parseMode02("42 0C 00 1A F8", pid: 0x0C)
    expect(rpm != nil, "rpm frame")
    expect(abs((Elm327Protocol.decodePid(0x0C, rpm) ?? 0) - 1726.0) < 0.001, "rpm 1726")
    let cat = Elm327Protocol.parseMode02("42 3C 00 0C 1A", pid: 0x3C)
    expect(abs((Elm327Protocol.decodePid(0x3C, cat) ?? 0) - 269.8) < 0.01, "catalyst 269.8")
    let o2 = Elm327Protocol.parseMode02("42 13 00 80", pid: 0x13)
    expect(abs((Elm327Protocol.decodePid(0x13, o2) ?? 0) - 0.64) < 0.001, "o2 0.64")
    expect(abs((Elm327Protocol.decodePid(0x2D, [0x80]) ?? 0) - 50.0) < 0.5, "egr 50")
}

test("voltage and protocol names") {
    expect(abs((Elm327Protocol.parseVoltage("14.1V") ?? 0) - 14.1) < 0.001, "voltage")
    expect(Elm327Protocol.parseVoltage("0.0V") == nil, "0V rejected")
    expectEqual(Elm327Protocol.protocolNumber(fromDPN: "A6"), 6)
    expectEqual(Elm327Protocol.protocolNumber(fromDPN: "A0"), 0)
    expectEqual(Elm327Protocol.protocolName(fromDPN: "A6"), "ISO 15765-4 CAN، ۱۱ بیت، ۵۰۰ کیلوبیت")
}

test("DTC bank") {
    let bank = DtcBank(entries: ["P0171": "مخلوط رقیق"])
    expectEqual(bank.describe("p0171"), "مخلوط رقیق")
    expect(bank.describe("P9999").contains("موجود نیست"), "fallback text")
    expectEqual(DtcBank.systemLabel("P0300"), "پیشرانه • P")
    expectEqual(DtcBank.systemLabel("C1234"), "شاسی • C")
}

test("Persian formatting") {
    expectEqual(FaFormat.num("12.5"), "۱۲٫۵")
    expectEqual(FaFormat.duration(65), "۰۱:۰۵")
    expectEqual(FaFormat.value(0x0C, 1726), "۱۷۲۶")
    expectEqual(FaFormat.value(0x05, 91), "۹۱")
    expectEqual(FaFormat.value(0x06, -1.5), "-۱٫۵")
    expectEqual(FaFormat.value(PID_BATTERY_VOLTAGE, 13.9), "۱۳٫۹")
}

test("simulator: connect, read codes, freeze frame, clear") {
    let client = Elm327Client()
    let sim = SimulatorTransport()
    var connected = false
    var protocolName = ""
    var supported = Set<Int>()
    var readiness: Readiness?
    var vin = ""
    var gotRpm = false
    var connectError: String?

    client.onConnected = { name, pids in
        protocolName = name
        supported = pids
        connected = true
    }
    client.onReadiness = { readiness = $0 }
    client.onVin = { vin = $0 }
    client.onValue = { pid, value in
        if pid == 0x0C && value > 500 { gotRpm = true }
    }
    client.onConnectionError = { connectError = $0 }

    client.connect(transport: sim, requestedPids: PidCatalog.requestedPids)
    let ok = pump(until: { (connected && readiness != nil && !vin.isEmpty && gotRpm) || connectError != nil }, timeout: 25)
    expect(ok, "simulator should connect and stream values (error: \(connectError ?? "none"))")
    expect(connectError == nil, "no connection error")
    expect(protocolName.contains("ISO 15765-4"), "protocol name: \(protocolName)")
    expect(supported.contains(0x0C), "RPM supported")
    expect(supported.contains(0x5E), "fuel rate supported")
    expectEqual(vin, "1D4GP00R55B123456")

    var report: DtcReport?
    var reportErr: String?
    client.readAllCodes { r, e in
        report = r
        reportErr = e
    }
    expect(pump(until: { report != nil || reportErr != nil }, timeout: 15), "readAllCodes callback")
    expect(reportErr == nil, "no codes error: \(reportErr ?? "")")
    expectEqual(report?.stored, ["P0171", "P0300", "P0420"])
    expectEqual(report?.pending, ["P0133"])
    expectEqual(report?.permanent, ["P0420"])

    var frame: FreezeFrame?
    var frameDone = false
    client.readFreezeFrame { f in
        frame = f
        frameDone = true
    }
    expect(pump(until: { frameDone }, timeout: 20), "freeze frame callback")
    expectEqual(frame?.dtc, "P0171")
    expect(abs((frame?.values[0x0C] ?? 0) - 1726.0) < 0.5, "freeze rpm")

    var cleared = false
    var clearDone = false
    client.clearCodes { ok, _ in
        cleared = ok
        clearDone = true
    }
    expect(pump(until: { clearDone }, timeout: 15), "clear callback")
    expect(cleared, "cleared ok")

    var report2: DtcReport?
    var done2 = false
    client.readAllCodes { r, _ in
        report2 = r
        done2 = true
    }
    expect(pump(until: { done2 }, timeout: 15), "second read callback")
    expectEqual(report2?.stored, [])
    expectEqual(report2?.pending, [])
    expectEqual(report2?.permanent, ["P0420"])

    client.shutdown()
    pump(0.3)
}

test("polling: fast PIDs are prioritized and unanswered PIDs are quarantined") {
    let client = Elm327Client()
    let probe = ProbeTransport(wrapping: SimulatorTransport(), dropCommand: "011F")
    var connected = false
    var gotRpm = false
    var values: [Int: Double] = [:]
    var connectError: String?

    client.onConnected = { _, _ in connected = true }
    client.onValue = { pid, value in
        values[pid] = value
        if pid == 0x0C { gotRpm = true }
    }
    client.onConnectionError = { connectError = $0 }

    // A small mix of fast, rotating and slow PIDs; 0x1F is advertised but never answered.
    let requested = [0x0C, 0x0D, 0x05, 0x04, 0x11, 0x0B, 0x1F, 0x14, 0x15, 0x16]
    client.connect(transport: probe, requestedPids: requested)
    expect(pump(until: { (connected && gotRpm) || connectError != nil }, timeout: 20),
           "should connect (error: \(connectError ?? "none"))")
    expect(connectError == nil, "no connection error")

    pump(2.0)
    let counts = probe.counts()
    let rpmPolls = counts["010C"] ?? 0
    let slowPolls = counts["011F"] ?? 0
    expect(rpmPolls >= 3, "RPM should be polled repeatedly (got \(rpmPolls))")
    expect(slowPolls < rpmPolls, "RPM (\(rpmPolls)) must be polled more often than slow PID 011F (\(slowPolls))")
    expect((counts["010D"] ?? 0) >= 3, "speed PID should also be polled continuously")

    // After three consecutive timeouts, the unanswered PID is skipped for the session.
    let deadline = Date().addingTimeInterval(20)
    var quarantined = false
    while Date() < deadline {
        pump(0.5)
        let now = probe.counts()
        if (now["011F"] ?? 0) >= 3, let last = probe.lastTime("011F"),
           Date().timeIntervalSince(last) > 1.5 {
            quarantined = true
            break
        }
    }
    expect(quarantined, "unanswered PID should be quarantined after 3 misses")
    expect(values[0x0C] != nil && values[0x0D] != nil, "fast live values keep flowing")

    client.shutdown()
    pump(0.3)
}

print("\n\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
