import Foundation

/// ELM327 session: adapter initialisation, protocol discovery, PID polling, DTC read/clear
/// and freeze-frame reading. A Swift port of the Android ParsDiag `Elm327Client`.
public final class Elm327Client {

    // MARK: Callbacks (always invoked on the main queue)

    public var onConnected: ((String, Set<Int>) -> Void)?
    public var onReadiness: ((Readiness) -> Void)?
    public var onVin: ((String) -> Void)?
    public var onValue: ((Int, Double) -> Void)?
    public var onDisconnected: (() -> Void)?
    public var onConnectionError: ((String) -> Void)?

    // MARK: State

    private let ioQueue = DispatchQueue(label: "com.parsdiag.elm.io")
    private let pollQueue = DispatchQueue(label: "com.parsdiag.elm.poll")
    private let tokenLock = NSLock()
    private let rxCond = NSCondition()
    private let logLock = NSLock()

    private var rxBuffer = ""
    private var readerActive = false
    private var transport: Elm327Transport?
    private var running = false
    private var pollingBusy = false
    private var connectToken = 0
    private var pollTimer: DispatchSourceTimer?
    private var activePids: [Int] = []
    private var fastPids: [Int] = []
    private var rotationPids: [Int] = []
    private var rotationCursor = 0
    private var slowPids: [Int] = []
    private var slowCursor = 0
    private var missCounts: [Int: Int] = [:]
    private var quarantined = Set<Int>()
    private var initialMetaPending = false

    // Control commands (codes, freeze frame, readiness) must pre-empt the polling
    // sweep as soon as they are requested, not after the current sweep completes.
    private let pauseLock = NSLock()
    private var pauseCount = 0

    /// Highest-priority PIDs refreshed on every poll cycle (the two main gauges).
    private static let fastLane: [Int] = [0x0C, 0x0D]
    /// Medium-priority PIDs refreshed one per cycle in round-robin order
    /// (coolant, chart extras, battery).
    private static let rotationLane: [Int] = [0x05, 0x04, 0x11, 0x0B, PID_BATTERY_VOLTAGE]
    /// Round-robin slow lane: number of low-priority PIDs queried per cycle.
    private static let slowBatchSize = 2
    /// After this many consecutive failures a PID is skipped for the rest of the session
    /// (some ECUs advertise PIDs in the support bitmask but never answer them).
    private static let maxMisses = 3
    private static let pollInterval: TimeInterval = 0.04
    private var logLines: [String] = []
    private let maxLogLines = 400
    private var lastWorkingProtocol: Int

    private static let defaultsKey = "cd_last_protocol"
    private static let vinRegex = try! NSRegularExpression(pattern: "^[A-HJ-NPR-Z0-9]{17}$")

    public init() {
        lastWorkingProtocol = UserDefaults.standard.integer(forKey: Elm327Client.defaultsKey)
    }

    public var trafficLog: String {
        logLock.lock()
        defer { logLock.unlock() }
        return logLines.joined(separator: "\n")
    }

    public func clearSavedProtocol() {
        lastWorkingProtocol = 0
        UserDefaults.standard.removeObject(forKey: Elm327Client.defaultsKey)
    }

    // MARK: - Connect

    public func connect(transport: Elm327Transport, requestedPids: [Int] = PidCatalog.requestedPids) {
        let token: Int = {
            tokenLock.lock()
            connectToken += 1
            let t = connectToken
            tokenLock.unlock()
            return t
        }()
        clearTrafficLog()
        addLog("شروع اتصال به \(transport.displayName) (\(transport.detail))")
        ioQueue.async { [weak self] in
            self?.doConnect(transport: transport, requested: requestedPids, token: token)
        }
    }

    public func cancelConnect() {
        tokenLock.lock()
        connectToken += 1
        tokenLock.unlock()
        running = false
        stopPolling()
        ioQueue.async { [weak self] in self?.closeTransport() }
    }

    private func isCurrent(_ token: Int) -> Bool {
        tokenLock.lock()
        defer { tokenLock.unlock() }
        return token == connectToken
    }

    /// Marks a control operation (codes / freeze frame / readiness) as pending. Called
    /// synchronously from the caller's thread so the poll loop stops between commands.
    private func beginControl() {
        pauseLock.lock()
        pauseCount += 1
        pauseLock.unlock()
    }

    private func endControl() {
        pauseLock.lock()
        pauseCount = max(0, pauseCount - 1)
        pauseLock.unlock()
    }

    private var isPaused: Bool {
        pauseLock.lock()
        defer { pauseLock.unlock() }
        return pauseCount > 0
    }

    private func resetControlState() {
        pauseLock.lock()
        pauseCount = 0
        pauseLock.unlock()
    }

    private func doConnect(transport newTransport: Elm327Transport, requested: [Int], token: Int) {
        do {
            if !isCurrent(token) { return }
            closeTransport()
            running = false
            activePids = []
            fastPids = []
            rotationPids = []
            rotationCursor = 0
            slowPids = []
            slowCursor = 0
            missCounts = [:]
            quarantined = []
            initialMetaPending = false
            resetControlState()

            addLog("در حال باز کردن کانال ارتباطی…")
            newTransport.onData = { [weak self] data in
                self?.handleIncoming(data)
            }
            newTransport.onClosed = { [weak self] _ in
                self?.transportClosed()
            }
            let sem = DispatchSemaphore(value: 0)
            var openResult: Result<Void, Error>?
            newTransport.open { result in
                openResult = result
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 20)
            if let r = openResult {
                if case .failure(let e) = r { throw e }
            } else {
                throw TransportError.openFailed("اتصال به دانگل برقرار نشد.")
            }
            if !isCurrent(token) {
                newTransport.onData = nil
                newTransport.onClosed = nil
                newTransport.close()
                return
            }
            transport = newTransport
            rxCond.lock()
            rxBuffer = ""
            readerActive = true
            rxCond.unlock()
            addLog("کانال ارتباطی برقرار شد؛ شروع شناسایی دانگل.")

            // Initialise ELM327
            var atz = safeCommand("ATZ", timeoutMs: 4500)
            if !Elm327Protocol.looksLikeElm(atz) {
                usleep(350_000)
                atz = safeCommand("ATZ", timeoutMs: 6000)
            }
            if !isCurrent(token) { closeTransport(); return }
            let ati = safeCommand("ATI", timeoutMs: 1500)
            let adapterResponded = Elm327Protocol.looksLikeElm(atz) || Elm327Protocol.looksLikeElm(ati)
            addLog("دانگل پاسخ داد: " + (adapterResponded ? "بله" : "خیر"))
            if !adapterResponded {
                addLog("ATZ: \(atz.trimmingCharacters(in: .whitespacesAndNewlines)) | ATI: \(ati.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
            _ = safeCommand("ATE0", timeoutMs: 1200)
            _ = safeCommand("ATL0", timeoutMs: 800)
            _ = safeCommand("ATS1", timeoutMs: 800)
            _ = safeCommand("ATH0", timeoutMs: 800)
            let atDesc = safeCommand("AT@1", timeoutMs: 1200)
            addLog("شناسه دانگل (AT@1): " + atDesc.trimmingCharacters(in: .whitespacesAndNewlines))
            _ = safeCommand("ATAT1", timeoutMs: 600)
            _ = safeCommand("ATST64", timeoutMs: 600)
            let voltage = safeCommand("ATRV", timeoutMs: 1200)
            addLog("ولتاژ پریز OBD (ATRV): " + voltage.trimmingCharacters(in: .whitespacesAndNewlines))

            var supported = Set<Int>()
            var pid00: [UInt8]?

            let saved = lastWorkingProtocol
            if saved > 0 {
                addLog("پروتکل موفق قبلی: \(saved) (\(Elm327Protocol.protocolLabel(saved)))")
                _ = safeCommand("ATSP\(saved)", timeoutMs: 1200)
                if saved == 3 || saved == 4 || saved == 5 {
                    _ = safeCommand("ATKW0", timeoutMs: 600)
                }
                pid00 = Elm327Protocol.parseMode01(safeCommand("0100", timeoutMs: 9000), pid: 0x00)
                if pid00 != nil {
                    addLog("اتصال با همان پروتکل قبلی برقرار شد.")
                }
            }

            if pid00 == nil {
                _ = safeCommand("ATSP0", timeoutMs: 1500)
                let autoResponse = safeCommand("0100", timeoutMs: 15000)
                pid00 = Elm327Protocol.parseMode01(autoResponse, pid: 0x00)
                if pid00 == nil {
                    let up = autoResponse.uppercased()
                    addLog("جستجوی خودکار پروتکل ناموفق بود"
                        + (up.contains("UNABLE TO CONNECT") ? " (UNABLE TO CONNECT)" : "")
                        + "؛ شروع تلاش دستی روی پروتکل‌های OBD-II…")
                    pid00 = tryManualProtocols(token: token)
                }
            }

            guard let pid00Data = pid00 else {
                let dpn = safeCommand("ATDPN", timeoutMs: 1200)
                addLog("پروتکل انتخاب‌شده (ATDPN): " + dpn.trimmingCharacters(in: .whitespacesAndNewlines))
                addLog(adapterResponded
                    ? "دانگل پاسخ می‌دهد اما ECU خودرو به هیچ پروتکل OBD-II پاسخ نداد."
                    : "دانگل به دستورات AT پاسخ نداد.")
                throw TransportError.openFailed(adapterResponded ? "no_ecu" : "no_adapter")
            }
            supported.formUnion(Elm327Protocol.parseSupported(pid00Data, base: 0x00))

            if supported.contains(0x20) {
                if let d = queryMode01Raw(0x20, timeoutMs: 4000) {
                    supported.formUnion(Elm327Protocol.parseSupported(d, base: 0x20))
                }
            }
            if supported.contains(0x40) {
                if let d = queryMode01Raw(0x40, timeoutMs: 4000) {
                    supported.formUnion(Elm327Protocol.parseSupported(d, base: 0x40))
                }
            }

            let dpn = safeCommand("ATDPN", timeoutMs: 1200)
            let protocolName = Elm327Protocol.protocolName(fromDPN: dpn)
            let protocolNumber = Elm327Protocol.protocolNumber(fromDPN: dpn)
            if protocolNumber > 0 {
                lastWorkingProtocol = protocolNumber
                UserDefaults.standard.set(protocolNumber, forKey: Elm327Client.defaultsKey)
            }
            addLog("پروتکل خودرو: \(protocolName) | تعداد PID پشتیبانی‌شده: \(supported.count)")

            activePids = requested.filter { $0 == PID_BATTERY_VOLTAGE || supported.contains($0) }
            let activeSet = Set(activePids)
            fastPids = Elm327Client.fastLane.filter { activeSet.contains($0) }
            rotationPids = Elm327Client.rotationLane.filter { activeSet.contains($0) }
            let scheduled = Set(Elm327Client.fastLane + Elm327Client.rotationLane)
            slowPids = activePids.filter { !scheduled.contains($0) }
            rotationCursor = 0
            slowCursor = 0
            missCounts = [:]
            quarantined = []
            initialMetaPending = true

            if !isCurrent(token) { closeTransport(); return }
            running = true
            let supportedCopy = supported
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isCurrent(token) else { return }
                self.onConnected?(protocolName, supportedCopy)
            }

            // Start streaming live data immediately. Readiness and VIN are read once,
            // right after the first fast poll sweep, so they no longer delay live values.
            startPolling(token: token)
        } catch {
            running = false
            closeTransport()
            let msg = friendlyError(error)
            addLog("خطای اتصال: \(msg) [\(error.localizedDescription)]")
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isCurrent(token) else { return }
                self.onConnectionError?(msg)
            }
        }
    }

    // MARK: - Manual protocol sweep

    private func tryManualProtocols(token: Int) -> [UInt8]? {
        addLog("— تست دستی همه پروتکل‌های OBD-II —")
        _ = safeCommand("ATD", timeoutMs: 1500)
        _ = safeCommand("ATE0", timeoutMs: 800)
        _ = safeCommand("ATL0", timeoutMs: 600)
        _ = safeCommand("ATS1", timeoutMs: 600)
        _ = safeCommand("ATH0", timeoutMs: 600)
        _ = safeCommand("ATAT1", timeoutMs: 600)
        _ = safeCommand("ATST64", timeoutMs: 600)

        // CAN first (fast and most common), then KWP, ISO 9141, J1850.
        for p in [6, 7, 8, 9, 5, 3, 4, 1, 2] {
            if !isCurrent(token) { return nil }
            if let data = probeProtocol(p) {
                addLog("پروتکل \(p) (\(Elm327Protocol.protocolLabel(p))) پاسخ داد؛ با همین پروتکل ادامه می‌دهیم.")
                lastWorkingProtocol = p
                return data
            }
        }

        addLog("هیچ‌کدام از پروتکل‌های OBD-II پاسخ ندادند.")
        addLog("تلاش نهایی با جستجوی خودکار و تایمینگ کندتر…")
        _ = safeCommand("ATAT2", timeoutMs: 600)
        _ = safeCommand("ATST96", timeoutMs: 600)
        _ = safeCommand("ATSP0", timeoutMs: 1500)
        let data = Elm327Protocol.parseMode01(safeCommand("0100", timeoutMs: 22000), pid: 0x00)
        if data != nil {
            addLog("جستجوی خودکار در تلاش دوم موفق شد.")
        }
        return data
    }

    private func probeProtocol(_ p: Int) -> [UInt8]? {
        let kline = (p == 3 || p == 4 || p == 5)
        let sp = safeCommand("ATSP\(p)", timeoutMs: 1500)
        if sp.contains("?") {
            addLog("پروتکل \(p) (\(Elm327Protocol.protocolLabel(p))): این دانگل پشتیبانی نمی‌کند")
            return nil
        }
        if kline {
            // Many non-US ECUs use non-standard keyword bytes; without ATKW0 the ELM rejects the handshake.
            _ = safeCommand("ATKW0", timeoutMs: 600)
            _ = safeCommand("ATSW00", timeoutMs: 600)
            _ = safeCommand("ATST64", timeoutMs: 600)
        }

        if let data = request0100(timeoutMs: kline ? 6000 : 3500) { return data }

        if p == 3 {
            _ = safeCommand("ATIB10", timeoutMs: 600)
            if let data = request0100(timeoutMs: 6000) {
                addLog("ISO 9141 با آدرس init 0x10 پاسخ داد.")
                return data
            }
            logInitHandshake("ATSI", label: "ISO 9141 / آدرس 0x10")
            if let data = request0100(timeoutMs: 6000) {
                addLog("ISO 9141 پس از init دستی پاسخ داد.")
                return data
            }
        } else if p == 4 {
            _ = safeCommand("ATIIA10", timeoutMs: 600)
            if let data = request0100(timeoutMs: 6000) {
                addLog("KWP 5-baud با آدرس init 0x10 پاسخ داد.")
                return data
            }
            logInitHandshake("ATSI", label: "KWP 5-baud / آدرس 0x10")
            if let data = request0100(timeoutMs: 6000) {
                addLog("KWP 5-baud پس از init دستی پاسخ داد.")
                return data
            }
        } else if p == 5 {
            logInitHandshake("ATFI", label: "KWP fast")
            if let data = request0100(timeoutMs: 6000) {
                addLog("KWP سریع پس از init دستی پاسخ داد.")
                return data
            }
        }
        return nil
    }

    private func logInitHandshake(_ cmd: String, label: String) {
        _ = safeCommand("ATH1", timeoutMs: 600)
        let resp = safeCommand(cmd, timeoutMs: 3000)
        let text = Elm327Protocol.compact(resp)
        addLog("init \(label): " + (text.isEmpty ? "(بدون پاسخ)" : text))
        _ = safeCommand("ATH0", timeoutMs: 600)
    }

    private func request0100(timeoutMs: Int) -> [UInt8]? {
        let resp = safeCommand("0100", timeoutMs: timeoutMs)
        if let data = Elm327Protocol.parseMode01(resp, pid: 0x00) { return data }
        // On slow K-line ECUs the first request after the handshake is often swallowed.
        let up = resp.uppercased()
        let retry = (up.contains("BUS INIT") || up.contains("SEARCHING") || up.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            && !up.contains("UNABLE TO CONNECT")
        if retry {
            return Elm327Protocol.parseMode01(safeCommand("0100", timeoutMs: timeoutMs), pid: 0x00)
        }
        return nil
    }

    private func readVin() -> String? {
        _ = safeCommand("ATH1", timeoutMs: 600)
        let resp = safeCommand("0902", timeoutMs: 5000)
        _ = safeCommand("ATH0", timeoutMs: 600)
        guard let vin = Elm327Protocol.parseVin(resp) else { return nil }
        let range = NSRange(vin.startIndex..., in: vin)
        if Elm327Client.vinRegex.firstMatch(in: vin, range: range) != nil { return vin }
        return nil
    }

    // MARK: - Polling

    private func startPolling(token: Int) {
        stopPolling()
        let timer = DispatchSource.makeTimerSource(queue: pollQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(Int(Elm327Client.pollInterval * 1000)))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            guard self.running, !self.isPaused, !self.pollingBusy, self.isCurrent(token) else { return }
            self.pollingBusy = true
            self.ioQueue.async {
                defer { self.pollingBusy = false }
                guard self.running, !self.isPaused, self.isCurrent(token) else { return }
                self.pollOnce(token: token)
            }
        }
        timer.resume()
        pollTimer = timer
    }

    /// One polling cycle: the two main gauges always, one rotating medium-priority
    /// PID and a small round-robin slice of the slow PIDs. An ELM327 can only process
    /// one request at a time, so querying all ~45 PIDs in every sweep made the live
    /// dashboard update only once every several seconds.
    private func pollOnce(token: Int) {
        for pid in fastPids {
            if !running || isPaused || !isCurrent(token) { return }
            if quarantined.contains(pid) { continue }
            queryAndEmit(pid: pid, token: token)
        }

        let rotationTotal = rotationPids.count
        if rotationTotal > 0 {
            var inspected = 0
            while inspected < rotationTotal {
                if !running || isPaused || !isCurrent(token) { return }
                let idx = rotationCursor % rotationTotal
                rotationCursor = (idx + 1) % rotationTotal
                inspected += 1
                let pid = rotationPids[idx]
                if quarantined.contains(pid) { continue }
                queryAndEmit(pid: pid, token: token)
                break
            }
        }

        let total = slowPids.count
        if total > 0 {
            var served = 0
            var inspected = 0
            while served < Elm327Client.slowBatchSize && inspected < total {
                if !running || isPaused || !isCurrent(token) { return }
                let idx = slowCursor % total
                slowCursor = (idx + 1) % total
                inspected += 1
                let pid = slowPids[idx]
                if quarantined.contains(pid) { continue }
                served += 1
                queryAndEmit(pid: pid, token: token)
            }
        }

        if initialMetaPending {
            if !running || isPaused || !isCurrent(token) { return }
            initialMetaPending = false
            readInitialMetadata(token: token)
        }
    }

    private func queryAndEmit(pid: Int, token: Int) {
        if pid == PID_BATTERY_VOLTAGE {
            if let v = readBatteryVoltage() {
                noteSuccess(pid)
                emit(pid, v, token: token)
            } else {
                noteFailure(pid)
            }
            return
        }
        guard let data = queryMode01Raw(pid, timeoutMs: 700),
              let v = Elm327Protocol.decodePid(pid, data) else {
            noteFailure(pid)
            return
        }
        noteSuccess(pid)
        emit(pid, v, token: token)
    }

    private func emit(_ pid: Int, _ value: Double, token: Int) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.running, self.isCurrent(token) else { return }
            self.onValue?(pid, value)
        }
    }

    private func noteSuccess(_ pid: Int) {
        if missCounts[pid] != nil { missCounts[pid] = 0 }
    }

    private func noteFailure(_ pid: Int) {
        let misses = (missCounts[pid] ?? 0) + 1
        missCounts[pid] = misses
        if misses >= Elm327Client.maxMisses, !quarantined.contains(pid) {
            quarantined.insert(pid)
            let label = pid == PID_BATTERY_VOLTAGE ? "ATRV" : String(format: "01%02X", pid)
            addLog("پاسخ‌ندادن مکرر \(label)؛ این مورد تا اتصال بعدی از نظرسنجی کنار گذاشته شد.")
        }
    }

    /// Emission readiness + VIN, read once after the first live sweep.
    private func readInitialMetadata(token: Int) {
        if let r = Elm327Protocol.parseReadiness(safeCommand("0101", timeoutMs: 3000)) {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isCurrent(token) else { return }
                self.onReadiness?(r)
            }
        }
        if let vin = readVin() {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.isCurrent(token) else { return }
                self.onVin?(vin)
            }
        }
    }

    private func stopPolling() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    private func transportClosed() {
        ioQueue.async { [weak self] in
            guard let self = self, self.running else { return }
            self.handleLostConnection()
        }
    }

    private func handleLostConnection() {
        guard running else { return }
        running = false
        stopPolling()
        closeTransport()
        DispatchQueue.main.async { [weak self] in
            self?.onDisconnected?()
        }
    }

    public func disconnect() {
        tokenLock.lock()
        connectToken += 1
        tokenLock.unlock()
        let wasRunning = running
        running = false
        stopPolling()
        ioQueue.async { [weak self] in
            self?.closeTransport()
            if wasRunning {
                DispatchQueue.main.async { [weak self] in self?.onDisconnected?() }
            }
        }
    }

    public func shutdown() {
        tokenLock.lock()
        connectToken += 1
        tokenLock.unlock()
        running = false
        stopPolling()
        closeTransport()
    }

    // MARK: - DTC read / clear / freeze frame

    /// Reads stored (03), pending (07) and permanent (0A) codes. Calls back with either a
    /// report or a Persian error message.
    public func readAllCodes(completion: @escaping (DtcReport?, String?) -> Void) {
        beginControl()
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            defer { self.endControl() }
            guard self.running else {
                DispatchQueue.main.async { completion(nil, "ارتباط با دانگل برقرار نیست.") }
                return
            }
            do {
                var report = DtcReport()
                let storedResp = try self.sendCommand("03", timeoutMs: 5000)
                if Elm327Protocol.isLinkError(storedResp) {
                    DispatchQueue.main.async {
                        completion(nil, "ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید.")
                    }
                    return
                }
                report.stored = Elm327Protocol.parseDtcResponse(storedResp, modeByte: 0x43)
                report.pending = Elm327Protocol.parseDtcResponse(self.safeCommand("07", timeoutMs: 4000), modeByte: 0x47)
                report.permanent = Elm327Protocol.parseDtcResponse(self.safeCommand("0A", timeoutMs: 4000), modeByte: 0x4A)
                DispatchQueue.main.async { completion(report, nil) }
            } catch {
                let msg = self.friendlyError(error)
                DispatchQueue.main.async { completion(nil, msg) }
            }
        }
    }

    public func clearCodes(completion: @escaping (Bool, String) -> Void) {
        beginControl()
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            defer { self.endControl() }
            guard self.running else {
                DispatchQueue.main.async { completion(false, "ارتباط با دانگل برقرار نیست.") }
                return
            }
            do {
                let resp = try self.sendCommand("04", timeoutMs: 5000)
                let upper = resp.uppercased()
                if Elm327Protocol.isLinkError(resp) {
                    DispatchQueue.main.async {
                        completion(false, "ارتباط با ECU برقرار نشد. سوئیچ خودرو را باز کنید و دوباره تلاش کنید.")
                    }
                    return
                }
                let ok = upper.replacingOccurrences(of: " ", with: "").contains("44")
                if ok {
                    usleep(350_000)
                    DispatchQueue.main.async { completion(true, "کدهای خطا با موفقیت از ECU پاک شدند.") }
                } else {
                    DispatchQueue.main.async {
                        completion(false, "ECU درخواست پاک کردن کدها را نپذیرفت. سوئیچ را باز و دوباره تلاش کنید.")
                    }
                }
            } catch {
                let msg = self.friendlyError(error)
                DispatchQueue.main.async { completion(false, msg) }
            }
        }
    }

    /// Re-reads mode 01 PID 01 (MIL status, DTC count and readiness monitors).
    public func refreshReadiness(completion: @escaping (Readiness?) -> Void) {
        beginControl()
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            defer { self.endControl() }
            guard self.running else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let resp = self.safeCommand("0101", timeoutMs: 3000)
            let r = Elm327Protocol.parseReadiness(resp)
            DispatchQueue.main.async { completion(r) }
        }
    }

    /// Reads the freeze-frame snapshot (mode 02, frame 0); nil when none is stored.
    public func readFreezeFrame(completion: @escaping (FreezeFrame?) -> Void) {
        beginControl()
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            defer { self.endControl() }
            guard self.running else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            guard let dtcData = Elm327Protocol.parseMode02(self.safeCommand("020200", timeoutMs: 4000), pid: 0x02),
                  dtcData.count >= 2 else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let a = Int(dtcData[0])
            let b = Int(dtcData[1])
            if a == 0 && b == 0 {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            var frame = FreezeFrame()
            frame.dtc = Elm327Protocol.decodeDtc(a, b)
            for pid in [0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0F, 0x11] {
                let resp = self.safeCommand(String(format: "02%02X00", pid), timeoutMs: 3000)
                if let d = Elm327Protocol.parseMode02(resp, pid: pid),
                   let v = Elm327Protocol.decodePid(pid, d) {
                    frame.values[pid] = v
                }
            }
            DispatchQueue.main.async { completion(frame) }
        }
    }

    // MARK: - Low level I/O

    private func handleIncoming(_ data: Data) {
        guard let text = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .isoLatin1) else { return }
        rxCond.lock()
        if readerActive {
            rxBuffer += text
        }
        rxCond.broadcast()
        rxCond.unlock()
    }

    private func drainInput() {
        rxCond.lock()
        rxBuffer = ""
        rxCond.unlock()
    }

    private func sendCommand(_ cmd: String, timeoutMs: Int) throws -> String {
        guard let t = transport, readerActive else { throw TransportError.notConnected }
        drainInput()
        addLog("→ " + cmd)
        try t.write(Data((cmd + "\r").utf8))
        let response = readResponse(timeoutMs)
        let compact = response
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let clipped = compact.count > 300 ? String(compact.prefix(300)) + "…" : compact
        addLog("← " + (clipped.isEmpty ? "(بدون پاسخ)" : clipped))
        return response
    }

    private func readResponse(_ timeoutMs: Int) -> String {
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
        rxCond.lock()
        defer { rxCond.unlock() }
        while true {
            if let prompt = rxBuffer.firstIndex(of: ">") {
                let result = String(rxBuffer[..<prompt])
                rxBuffer.removeSubrange(rxBuffer.startIndex...prompt)
                return result
            }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                let result = rxBuffer
                rxBuffer = ""
                return result
            }
            if !readerActive {
                let result = rxBuffer
                rxBuffer = ""
                return result
            }
            _ = rxCond.wait(until: Date().addingTimeInterval(min(remaining, 0.1)))
        }
    }

    private func safeCommand(_ cmd: String, timeoutMs: Int) -> String {
        (try? sendCommand(cmd, timeoutMs: timeoutMs)) ?? ""
    }

    private func queryMode01Raw(_ pid: Int, timeoutMs: Int) -> [UInt8]? {
        let cmd = String(format: "01%02X", pid)
        let resp = safeCommand(cmd, timeoutMs: timeoutMs)
        return Elm327Protocol.parseMode01(resp, pid: pid)
    }

    private func readBatteryVoltage() -> Double? {
        let resp = safeCommand("ATRV", timeoutMs: 700)
        return Elm327Protocol.parseVoltage(resp)
    }

    private func closeTransport() {
        stopPolling()
        rxCond.lock()
        readerActive = false
        rxBuffer = ""
        rxCond.broadcast()
        rxCond.unlock()
        if let t = transport {
            t.onData = nil
            t.onClosed = nil
            t.close()
        }
        transport = nil
    }

    private func friendlyError(_ error: Error) -> String {
        let msg = error.localizedDescription
        if msg == "no_ecu" {
            return "دانگل به رایانه وصل شد، اما ECU خودرو به هیچ‌یک از پروتکل‌های OBD-II پاسخ نداد. "
                + "سوئیچ را باز کنید، از محکم بودن دانگل در پریز مطمئن شوید و دوباره تلاش کنید. "
                + "اگر با برنامه دیگری هم وصل نشد، مشکل از دانگل یا ناسازگاری خودرو با OBD-II است."
        }
        if msg == "no_adapter" {
            return "دانگل به دستورات پاسخ نداد. مطمئن شوید دستگاه درست انتخاب شده و دانگل سالم است."
        }
        if msg.contains("read failed") || msg.contains("socket") || msg.contains("closed") || msg.contains("not_connected") {
            return "اتصال به دانگل برقرار نشد. مطمئن شوید دانگل روشن است، در تنظیمات بلوتوث مک جفت شده و در محدوده بلوتوث قرار دارد."
        }
        return "اتصال به دانگل برقرار نشد. لطفاً اتصال دانگل و باز بودن سوئیچ خودرو را بررسی کنید و دوباره تلاش کنید."
    }

    // MARK: - Traffic log

    public func clearTrafficLog() {
        logLock.lock()
        logLines.removeAll()
        logLock.unlock()
    }

    private func addLog(_ line: String) {
        logLock.lock()
        logLines.append(line)
        if logLines.count > maxLogLines {
            logLines.removeFirst(logLines.count - maxLogLines)
        }
        logLock.unlock()
    }
}
