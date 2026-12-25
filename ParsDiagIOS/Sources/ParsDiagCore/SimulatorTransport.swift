import Foundation

/// Offline demo "car + ELM327 adapter" so the whole app can be explored without a dongle.
public final class SimulatorTransport: Elm327Transport {
    public let displayName = "حالت نمایشی"
    public let detail = "خودروی شبیه‌سازی‌شده — بدون نیاز به دانگل"

    public var onData: ((Data) -> Void)?
    public var onClosed: ((Error?) -> Void)?

    private let queue = DispatchQueue(label: "com.parsdiag.simulator")
    private var isOpen = false
    private var headersOn = false
    private var protocolNumber = 6
    private var pendingBuffer = ""
    private var stored: [String] = ["P0171", "P0300", "P0420"]
    private var pending: [String] = ["P0133"]
    private var permanent: [String] = ["P0420"]

    private let startedAt = Date()
    private var lastDynamics = Date()
    private var distanceKm = 1234.0
    private var lastSpeed = 0.0

    private static let supported: Set<Int> = [
        0x01, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F,
        0x10, 0x11, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B,
        0x1F, 0x20, 0x21, 0x23, 0x2D, 0x2E, 0x2F, 0x30, 0x31, 0x32, 0x33, 0x3C,
        0x40, 0x42, 0x43, 0x45, 0x46, 0x53, 0x5C, 0x5E,
    ]

    public init() {}

    public func open(completion: @escaping (Result<Void, Error>) -> Void) {
        queue.asyncAfter(deadline: .now() + 0.35) {
            self.isOpen = true
            self.pendingBuffer = ""
            completion(.success(()))
        }
    }

    public func close() {
        queue.async {
            self.isOpen = false
        }
    }

    public func write(_ data: Data) throws {
        guard let text = String(data: data, encoding: .ascii) else { return }
        queue.async {
            guard self.isOpen else { return }
            self.pendingBuffer += text
            while let idx = self.pendingBuffer.firstIndex(where: { $0 == "\r" || $0 == "\n" }) {
                let cmd = String(self.pendingBuffer[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
                self.pendingBuffer = String(self.pendingBuffer[self.pendingBuffer.index(after: idx)...])
                if cmd.isEmpty { continue }
                self.handle(cmd)
            }
        }
    }

    // MARK: - Command handling

    private func handle(_ raw: String) {
        let cmd = raw.uppercased().replacingOccurrences(of: " ", with: "")
        let delay: Double
        let response: String

        switch cmd {
        case "ATZ":
            headersOn = false
            protocolNumber = 6
            response = "\rELM327 v2.1"
            delay = 0.25
        case "ATI":
            response = "ELM327 v2.1"
            delay = 0.05
        case "AT@1":
            response = "OBDII v2.1"
            delay = 0.04
        case "ATE0", "ATE1", "ATL0", "ATL1", "ATS0", "ATS1", "ATAT0", "ATAT1", "ATAT2",
             "ATD", "ATKW0", "ATSW00", "ATIB10", "ATIIA10", "ATSI", "ATFI":
            response = "OK"
            delay = 0.03
        case "ATH0":
            headersOn = false
            response = "OK"
            delay = 0.03
        case "ATH1":
            headersOn = true
            response = "OK"
            delay = 0.03
        case "ATSP0":
            protocolNumber = 0
            response = "OK"
            delay = 0.04
        case "ATDPN":
            response = "A\(protocolNumber == 0 ? 6 : protocolNumber)"
            delay = 0.03
        case "ATDP":
            response = "ISO 15765-4 (CAN 11/500)"
            delay = 0.03
        case "ATRV":
            response = String(format: "%.1fV", batteryVoltage())
            delay = 0.03
        case "03":
            response = dtcLine(mode: 0x43, codes: stored)
            delay = 0.06
        case "07":
            response = dtcLine(mode: 0x47, codes: pending)
            delay = 0.06
        case "0A":
            response = dtcLine(mode: 0x4A, codes: permanent)
            delay = 0.06
        case "04":
            stored.removeAll()
            pending.removeAll()
            response = "44"
            delay = 0.08
        case "0902":
            response = vinResponse()
            delay = 0.10
        default:
            if cmd.hasPrefix("ATST") || cmd.hasPrefix("ATSP") {
                if cmd.hasPrefix("ATSP"), let n = Int(cmd.dropFirst(4)) {
                    protocolNumber = n
                }
                response = "OK"
                delay = 0.03
            } else if cmd.count == 4, cmd.hasPrefix("01") {
                let pid = Int(cmd.dropFirst(2), radix: 16) ?? -1
                response = mode01Response(pid)
                delay = 0.02
            } else if cmd.hasPrefix("02"), cmd.count == 6 {
                let pid = Int(cmd.dropFirst(2).prefix(2), radix: 16) ?? -1
                response = freezeFrameResponse(pid)
                delay = 0.03
            } else {
                response = "?"
                delay = 0.02
            }
        }

        queue.asyncAfter(deadline: .now() + delay) {
            guard self.isOpen else { return }
            let payload = response + "\r\r>"
            self.onData?(Data(payload.utf8))
        }
    }

    // MARK: - Mode 01 responses

    private func mode01Response(_ pid: Int) -> String {
        if pid == 0x00 || pid == 0x20 || pid == 0x40 || pid == 0x60 {
            if pid == 0x60 { return "NO DATA" }
            if pid == 0x00 { protocolNumber = 6 }
            return String(format: "41 %02X %@", pid, mask(base: pid))
        }
        if pid == 0x01 {
            let a = 0x80 | (stored.isEmpty ? 0 : min(stored.count, 0x7F))
            return String(format: "41 01 %02X 07 65 04", a)
        }
        guard SimulatorTransport.supported.contains(pid), let bytes = rawBytes(pid: pid) else {
            return "NO DATA"
        }
        let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        return String(format: "41 %02X %@", pid, hex)
    }

    private func mask(base: Int) -> String {
        var bytes = [0, 0, 0, 0]
        for i in 0..<32 {
            let pid = base + 1 + i
            if SimulatorTransport.supported.contains(pid) {
                bytes[i / 8] |= 1 << (7 - (i % 8))
            }
        }
        return bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    // MARK: - Simulated car dynamics

    private struct Car {
        var rpm: Double
        var speed: Double
        var load: Double
        var coolant: Double
        var intake: Double
        var ambient: Double
        var oil: Double
        var catalyst: Double
        var map: Double
        var maf: Double
        var throttle: Double
        var timing: Double
        var stft1: Double
        var ltft1: Double
        var stft2: Double
        var ltft2: Double
        var o2: [Double]
        var egr: Double
        var purge: Double
        var fuelLevel: Double
        var fuelPressure: Double
        var railPressure: Double
        var evapPa: Double
        var evapKpa: Double
        var baro: Double
        var moduleVoltage: Double
        var battery: Double
        var runtime: Double
        var distance: Double
        var distMil: Double
        var warmups: Double
    }

    private func car() -> Car {
        let now = Date()
        let t = now.timeIntervalSince(startedAt)
        let dt = max(0, min(now.timeIntervalSince(lastDynamics), 5))
        let phase = 2 * Double.pi * t / 70.0
        let speed = max(0, 55 + 45 * sin(phase - Double.pi / 2) + 7 * sin(2 * Double.pi * t / 17.0))
        lastDynamics = now
        distanceKm += lastSpeed * dt / 3600.0
        lastSpeed = speed

        let moving = speed > 2
        let rpmBase = moving ? 820 + speed * 26 : 820
        let rpm = max(760, min(4200, rpmBase + (moving ? 220 * sin(2 * Double.pi * t / 9.0) : 35 * sin(t * 1.3))))
        let accelDemand = max(0, cos(phase)) * 45
        let throttle = max(9, min(88, 11 + accelDemand + speed / 6.0 + 4 * sin(t / 3.0)))
        let load = max(14, min(92, 16 + throttle * 0.62 + 4 * sin(t / 4.0)))
        let map = max(24, min(99, 28 + load * 0.72))
        let maf = max(2.0, 1.8 + (rpm / 1000.0) * (1.2 + load / 100.0 * 4.6))
        let coolant = 84 + 8 * (1 - exp(-t / 25.0)) + 0.6 * sin(t / 9.0)
        let intake = 27 + 3.0 * sin(t / 13.0) - (moving ? 2.0 : 0.0)
        let oil = 86 + 12 * (1 - exp(-t / 40.0))
        let catalyst = 380 + 70 * (1 - exp(-t / 20.0)) + 8 * sin(t / 7.0)
        let timing = 8 + 14 * (1 - load / 100.0) + 2 * sin(t / 2.0)
        let stft1 = 2.4 * sin(t * 0.7) + 1.1 * sin(t * 2.1)
        let ltft1 = 1.6 + 0.5 * sin(t / 8.0)
        let stft2 = 1.8 * sin(t * 0.6 + 1.0)
        let ltft2 = 1.1 + 0.4 * sin(t / 9.0)
        let o2 = (0..<9).map { i -> Double in
            let f: Double = 2.4 + Double(i % 3) * 0.4
                              let p: Double = Double(i) * 1.1
                              return 0.45 + 0.33 * sin(t * f + p)
        }
        let battery = 14.1 + 0.15 * sin(t / 3.7) - (rpm > 1500 ? 0.05 : 0.1)
        return Car(
            rpm: rpm, speed: speed, load: load, coolant: coolant, intake: intake, ambient: 24,
            oil: oil, catalyst: catalyst, map: map, maf: maf, throttle: throttle, timing: timing,
            stft1: stft1, ltft1: ltft1, stft2: stft2, ltft2: ltft2, o2: o2,
            egr: max(0, 22 * sin(t / 5.0)), purge: 18 + 10 * sin(t / 6.0),
            fuelLevel: max(8, 62 - t / 900.0), fuelPressure: 330 + 15 * sin(t / 3.0),
            railPressure: 4200 + 600 * sin(t / 4.0),
            evapPa: -15 + 30 * sin(t / 11.0), evapKpa: 101 + 0.4 * sin(t / 9.0),
            baro: 101, moduleVoltage: 14.1 + 0.1 * sin(t / 5.0), battery: battery,
            runtime: 300 + t, distance: distanceKm, distMil: 86, warmups: 42
        )
    }

    private func batteryVoltage() -> Double {
        car().battery
    }

    private func rawBytes(pid: Int) -> [UInt8]? {
        let c = car()
        func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, Int(v.rounded())))) }
        func word(_ v: Double) -> [UInt8] {
            let i = max(0, min(65535, Int(v.rounded())))
            return [UInt8((i >> 8) & 0xFF), UInt8(i & 0xFF)]
        }
        switch pid {
        case 0x04: return [byte(c.load * 255.0 / 100.0)]
        case 0x05: return [byte(c.coolant + 40)]
        case 0x06: return [byte(c.stft1 * 128.0 / 100.0 + 128)]
        case 0x07: return [byte(c.ltft1 * 128.0 / 100.0 + 128)]
        case 0x08: return [byte(c.stft2 * 128.0 / 100.0 + 128)]
        case 0x09: return [byte(c.ltft2 * 128.0 / 100.0 + 128)]
        case 0x0A: return [byte(c.fuelPressure / 3.0)]
        case 0x0B: return [byte(c.map)]
        case 0x0C: return word(c.rpm * 4.0)
        case 0x0D: return [byte(c.speed)]
        case 0x0E: return [byte((c.timing + 64) * 2)]
        case 0x0F: return [byte(c.intake + 40)]
        case 0x10: return word(c.maf * 100.0)
        case 0x11: return [byte(c.throttle * 255.0 / 100.0)]
        case 0x13...0x1B:
            let idx = max(0, min(8, pid - 0x13))
            return [byte(c.o2[idx] * 200.0)]
        case 0x1F: return word(c.runtime)
        case 0x21: return word(c.distMil)
        case 0x23: return word(c.railPressure / 10.0)
        case 0x2D: return [byte(c.egr * 255.0 / 100.0)]
        case 0x2E: return [byte(c.purge * 255.0 / 100.0)]
        case 0x2F: return [byte(c.fuelLevel * 255.0 / 100.0)]
        case 0x30: return [byte(c.warmups)]
        case 0x31: return word(c.distance)
        case 0x32: return word((c.evapPa + 8192) * 4.0)
        case 0x33: return [byte(c.baro)]
        case 0x3C: return word((c.catalyst + 40) * 10.0)
        case 0x42: return word(c.moduleVoltage * 1000.0)
        case 0x43: return word(c.load * 255.0 / 100.0)
        case 0x45: return [byte(c.throttle * 255.0 / 100.0)]
        case 0x46: return [byte(c.ambient + 40)]
        case 0x53: return word(c.evapKpa * 200.0)
        case 0x5C: return [byte(c.oil + 40)]
        case 0x5E: return word(max(0.6, c.maf * 0.34) * 20.0)
        default: return nil
        }
    }

    // MARK: - DTC / freeze frame / VIN

    private func encodeDtc(_ code: String) -> (Int, Int)? {
        let chars = Array(code.uppercased())
        guard chars.count == 5 else { return nil }
        let letter = chars[0]
        let sys: Int
        switch letter {
        case "P": sys = 0
        case "C": sys = 1
        case "B": sys = 2
        case "U": sys = 3
        default: return nil
        }
        guard let d1 = Int(String(chars[1])), let d2 = Int(String(chars[2]), radix: 16),
              let d3 = Int(String(chars[3]), radix: 16), let d4 = Int(String(chars[4]), radix: 16) else {
            return nil
        }
        let a = (sys << 6) | ((d1 & 0x03) << 4) | (d2 & 0x0F)
        let b = ((d3 & 0x0F) << 4) | (d4 & 0x0F)
        return (a, b)
    }

    private func dtcLine(mode: Int, codes: [String]) -> String {
        var out = [String(format: "%02X", mode)]
        if codes.isEmpty {
            out.append(contentsOf: ["00", "00", "00", "00", "00", "00"])
        } else {
            for code in codes {
                if let (a, b) = encodeDtc(code) {
                    out.append(String(format: "%02X", a))
                    out.append(String(format: "%02X", b))
                }
            }
        }
        return out.joined(separator: " ")
    }

    private func freezeFrameResponse(_ pid: Int) -> String {
        if pid == 0x02 {
            let code = stored.first.flatMap { encodeDtc($0) } ?? (0, 0)
            return String(format: "42 02 00 %02X %02X", code.0, code.1)
        }
        let frames: [Int: String] = [
            0x04: "42 04 00 AD",
            0x05: "42 05 00 83",
            0x0B: "42 0B 00 34",
            0x0C: "42 0C 00 1A F8",
            0x0D: "42 0D 00 40",
            0x0F: "42 0F 00 43",
            0x11: "42 11 00 3D",
        ]
        return frames[pid] ?? "NO DATA"
    }

    private func vinResponse() -> String {
        let frames = [
            "10 14 49 02 01 31 44 34",
            "21 47 50 30 30 52 35 35",
            "22 42 31 32 33 34 35 36",
        ]
        if headersOn {
            return frames.map { "7E8 " + $0 }.joined(separator: "\r")
        }
        return frames.joined(separator: "\r")
    }
}
