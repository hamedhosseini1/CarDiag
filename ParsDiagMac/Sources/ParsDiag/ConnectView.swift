import SwiftUI
import IOBluetooth
import CoreBluetooth

final class BLEModel: ObservableObject {
    @Published var devices: [BLEDeviceInfo] = []
    @Published var state: CBManagerState = .unknown
    let scanner = BluetoothLEScanner()

    init() {
        scanner.onDevices = { [weak self] list in self?.devices = list }
        scanner.onState = { [weak self] s in self?.state = s }
    }

    func start() { scanner.start() }
    func stop() { scanner.stop() }
    func rescan() { scanner.rescan() }

    var stateText: String {
        switch state {
        case .poweredOn: return "در حال جستجوی دانگل‌های BLE…"
        case .poweredOff: return "بلوتوث مک خاموش است."
        case .unauthorized: return "اجازه استفاده از بلوتوث داده نشده است."
        case .unsupported: return "این مک از Bluetooth LE پشتیبانی نمی‌کند."
        default: return "آماده‌سازی بلوتوث…"
        }
    }
}

struct PairedItem: Identifiable {
    let id: String
    let name: String
    let device: IOBluetoothDevice
}

struct ConnectView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var diagnostics: DiagnosticsModel
    @StateObject private var ble = BLEModel()

    enum Mode: String, CaseIterable, Identifiable {
        case classic, ble, serial
        var id: String { rawValue }
        var title: String {
            switch self {
            case .classic: return "بلوتوث کلاسیک"
            case .ble: return "بلوتوث BLE"
            case .serial: return "USB / سریال"
            }
        }
        var icon: String {
            switch self {
            case .classic: return "antenna.radiowaves.left.and.right"
            case .ble: return "dot.radiowaves.left.and.right"
            case .serial: return "cable.connector"
            }
        }
    }

    @State private var mode: Mode = .classic
    @State private var paired: [PairedItem] = []
    @State private var serial: [SerialDeviceInfo] = []
    @State private var bluetoothOn = false
    @State private var showGuide = true
    @State private var showOtherDevices = false
    @State private var spin = false
    @Environment(\.parsDiagReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            switch model.state {
            case .connecting:
                connectingView
            case .failed(let message):
                failedView(message)
            default:
                idleView
            }
        }
        .onAppear {
            refreshDevices()
            if ProcessInfo.processInfo.environment["PARSDIAG_SNAPSHOT"] == nil {
                ble.start()
            }
        }
        .onDisappear {
            ble.stop()
        }
    }

    // MARK: - Idle / device picker

    private var idleView: some View {
        ScrollContainer {
            VStack(spacing: 26) {
                header
                HStack(alignment: .top, spacing: 20) {
                    mainCard
                    if showGuide { guideCard.frame(width: 292) }
                }
                .frame(maxWidth: 1080)
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 34)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(colors: [Palette.navy, Palette.cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 78, height: 78)
                    .shadow(color: Palette.cyan.opacity(0.35), radius: 18, x: 0, y: 10)
                Image(systemName: "car.side.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text("ParsDiag")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundColor(Palette.navy)
            Text("همراه هوشمند تشخیص خودرو")
                .font(AppFont.medium(15))
                .foregroundColor(Palette.muted)
        }
    }

    private var mainCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("اتصال به دانگل ELM327")
                    .font(AppFont.bold(18))
                    .foregroundColor(Palette.ink)
                Spacer()
                Button(action: refreshDevices) {
                    Label("بروزرسانی", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle(height: 34))
            }

            if let saved = model.savedDevice, saved.kind == "classic",
               let match = paired.first(where: { $0.id == saved.identifier }) {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Palette.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("آخرین دانگل: \(saved.name)")
                            .font(AppFont.medium(13))
                            .foregroundColor(Palette.ink)
                        Text("برای اتصال سریع کلیک کنید")
                            .font(AppFont.regular(11.5))
                            .foregroundColor(Palette.muted)
                    }
                    Spacer()
                    Button("اتصال سریع") { model.connectClassic(match.device) }
                        .buttonStyle(PrimaryButtonStyle(height: 36))
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.cyanSoft.opacity(0.65)))
            }

            // Mode selector
            HStack(spacing: 8) {
                ForEach(Mode.allCases) { m in
                    Button {
                        mode = m
                        if m == .ble { ble.start() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: m.icon).font(.system(size: 12, weight: .semibold))
                            Text(m.title).font(AppFont.medium(13))
                        }
                        .foregroundColor(mode == m ? .white : Palette.navy)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(mode == m ? Palette.navy : Palette.background)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            deviceList
                .frame(minHeight: 196, alignment: .top)

            Divider().background(Palette.stroke)

            Button {
                model.connectDemo()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.circle.fill")
                    Text("ورود به حالت نمایشی (بدون نیاز به دانگل)")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(tint: Palette.cyan, height: 46))

            Text("حالت نمایشی یک خودروی شبیه‌سازی‌شده با داده‌های زنده، کدهای خطا و داده‌های لحظه ثبت خطا را نشان می‌دهد تا بتوانید همه امکانات برنامه را بدون دانگل امتحان کنید.")
                .font(AppFont.regular(11.5))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white)
                .shadow(color: Palette.navy.opacity(0.08), radius: 22, x: 0, y: 10)
        )
    }

    @ViewBuilder
    private var deviceList: some View {
        switch mode {
        case .classic: classicList
        case .ble: bleList
        case .serial: serialList
        }
    }

    private var classicList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !bluetoothOn {
                infoBanner(icon: "exclamationmark.triangle.fill", color: Palette.amber, bg: Palette.amberSoft,
                           title: "بلوتوث مک خاموش است یا در دسترس نیست",
                           text: "از منوی بلوتوث مک آن را روشن کنید و سپس «بروزرسانی» را بزنید.")
            }
            if paired.isEmpty {
                emptyState(icon: "antenna.radiowaves.left.and.right",
                           title: "دانگل جفت‌شده‌ای پیدا نشد",
                           text: "دانگل را در System Settings → Bluetooth مک جفت کنید (PIN معمولاً ۱۲۳۴ یا ۰۰۰۰ است). سپس اینجا «بروزرسانی» را بزنید.")
            } else if !likelyPaired.isEmpty {
                ForEach(likelyPaired) { item in
                    deviceRow(icon: "antenna.radiowaves.left.and.right", title: item.name, subtitle: item.id, badge: "جفت‌شده") {
                        model.connectClassic(item.device)
                    }
                }
                if !otherPaired.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showOtherDevices.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showOtherDevices ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold))
                            Text(showOtherDevices ? "پنهان کردن سایر دستگاه‌ها" : "نمایش \(FaFormat.num("\(otherPaired.count)")) دستگاه جفت‌شده دیگر")
                            Spacer()
                        }
                        .font(AppFont.medium(12))
                        .foregroundColor(Palette.muted)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showOtherDevices {
                        ForEach(otherPaired) { item in
                            deviceRow(icon: "antenna.radiowaves.left.and.right", title: item.name, subtitle: item.id, badge: "جفت‌شده") {
                                model.connectClassic(item.device)
                            }
                        }
                    }
                }
            } else {
                ForEach(otherPaired) { item in
                    deviceRow(icon: "antenna.radiowaves.left.and.right", title: item.name, subtitle: item.id, badge: "جفت‌شده") {
                        model.connectClassic(item.device)
                    }
                }
            }
        }
    }

    private static let dongleKeywords = ["OBD", "ELM", "V-LINK", "VLINK", "VEEPEAK", "KONNWEI", "SCAN", "DIAG", "CAR"]

    private var likelyPaired: [PairedItem] {
        paired.filter { item in
            let n = item.name.uppercased()
            return ConnectView.dongleKeywords.contains { n.contains($0) }
        }
    }

    private var otherPaired: [PairedItem] {
        paired.filter { item in !likelyPaired.contains(where: { $0.id == item.id }) }
    }

    private var bleList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if ble.state != .poweredOn {
                infoBanner(icon: "exclamationmark.triangle.fill", color: Palette.amber, bg: Palette.amberSoft,
                           title: ble.stateText, text: "پس از روشن کردن بلوتوث، دکمه «جستجوی مجدد» را بزنید.")
            }
            if ble.devices.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(ble.state == .poweredOn ? "در حال جستجوی دانگل‌های BLE نزدیک… (دانگل باید روشن باشد)" : ble.stateText)
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                }
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                ForEach(ble.devices) { d in
                    deviceRow(icon: "dot.radiowaves.left.and.right", title: d.name, subtitle: d.detail, badge: nil) {
                        model.connectBLE(d)
                    }
                }
            }
            Button("جستجوی مجدد") { ble.rescan() }
                .buttonStyle(SecondaryButtonStyle(height: 34))
        }
    }

    private var serialList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if serial.isEmpty {
                emptyState(icon: "cable.connector",
                           title: "پورت سریالی پیدا نشد",
                           text: "دانگل USB را وصل کنید. اگر پورت نمایش داده نشد، درایور چیپ سریال (CH340 / CP2102 / FTDI) را نصب کنید و «بروزرسانی» را بزنید.")
            } else {
                ForEach(serial) { d in
                    deviceRow(icon: "cable.connector", title: d.name, subtitle: d.path, badge: "سریال") {
                        model.connectSerial(d)
                    }
                }
            }
        }
    }

    private func deviceRow(icon: String, title: String, subtitle: String, badge: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.cyanSoft)
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Palette.cyan)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.medium(14))
                    .foregroundColor(Palette.ink)
                Text(subtitle)
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundColor(Palette.muted)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Spacer()
            if let badge = badge {
                Chip(badge, fg: Palette.green, bg: Palette.greenSoft)
            }
            Button("اتصال", action: action)
                .buttonStyle(PrimaryButtonStyle(height: 34))
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.background))
    }

    private func emptyState(icon: String, title: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .regular))
                .foregroundColor(Palette.muted.opacity(0.6))
            Text(title)
                .font(AppFont.medium(13.5))
                .foregroundColor(Palette.ink)
            Text(text)
                .font(AppFont.regular(12))
                .foregroundColor(Palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    private func infoBanner(icon: String, color: Color, bg: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundColor(color).font(.system(size: 13))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.medium(12.5)).foregroundColor(Palette.ink)
                Text(text).font(AppFont.regular(11.5)).foregroundColor(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(bg))
    }

    // MARK: - Guide

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "list.number")
                    .foregroundColor(Palette.cyan)
                Text("راهنمای اتصال")
                    .font(AppFont.bold(15))
                    .foregroundColor(Palette.ink)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showGuide = false }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(Palette.muted)
                }
                .buttonStyle(.plain)
            }
            guideStep(number: "۱", title: "دانگل را وصل کنید",
                      text: "دانگل ELM327 را به پریز OBD-II خودرو (زیر داشبورد) وصل کنید و سوئیچ را باز کنید. چراغ دانگل باید روشن شود.")
            guideStep(number: "۲", title: "در مک جفت کنید",
                      text: "System Settings → Bluetooth را باز کنید و دانگل (مثلاً OBDII) را Pair کنید. PIN معمولاً ۱۲۳۴ یا ۰۰۰۰ است.")
            guideStep(number: "۳", title: "در ParsDiag وصل شوید",
                      text: "به این پنجره برگردید، دانگل را از فهرست انتخاب کنید و «اتصال» را بزنید. برنامه خودش پروتکل و ECU را پیدا می‌کند.")
            Divider()
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundColor(Palette.green)
                    .font(.system(size: 12))
                Text("سازگار با خودروهای استاندارد OBD-II: بنزینی اروپایی از ۲۰۰۱، آمریکایی از ۱۹۹۶ و دیزلی از ۲۰۰۴ به بعد.")
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white)
                .shadow(color: Palette.navy.opacity(0.06), radius: 18, x: 0, y: 8)
        )
    }

    private func guideStep(number: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text(number)
                .font(AppFont.bold(12.5))
                .foregroundColor(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Palette.cyan))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(AppFont.bold(13))
                    .foregroundColor(Palette.ink)
                Text(text)
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }
        }
    }

    // MARK: - Connecting

    private var connectingView: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .stroke(Palette.cyanSoft, lineWidth: 6)
                        .frame(width: 96, height: 96)
                    Circle()
                        .trim(from: 0, to: 0.28)
                        .stroke(Palette.cyan, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .frame(width: 96, height: 96)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true }
                        }
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(Palette.navy)
                }
                Text("در حال اتصال به \(model.deviceName)")
                    .font(AppFont.bold(20))
                    .foregroundColor(Palette.ink)
                Text(model.connectingStage)
                    .font(AppFont.medium(14))
                    .foregroundColor(Palette.cyan)
                    .multilineTextAlignment(.center)
                Text("زمان سپری‌شده: \(FaFormat.num("\(model.connectSeconds)")) ثانیه")
                    .font(AppFont.regular(12))
                    .foregroundColor(Palette.muted)
                    .monospacedDigit()

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(recentLogLines.suffix(4).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(AppFont.regular(11))
                            .foregroundColor(Palette.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .frame(width: 440, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.background))

                Text("در اتصال اول، جستجوی پروتکل ممکن است تا ۳۰ ثانیه طول بکشد. لطفاً صبر کنید…")
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)

                Button("لغو اتصال") { model.cancelConnect() }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.red, height: 40))
            }
            .padding(34)
            .frame(width: 560)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: Palette.navy.opacity(0.1), radius: 30, x: 0, y: 14)
            )
            Spacer()
        }
    }

    private var recentLogLines: [String] {
        _ = diagnostics.revision
        let lines = model.client.trafficLog.components(separatedBy: .newlines).filter { !$0.isEmpty }
        return lines.suffix(4).map { Elm327Protocol.compact($0, limit: 90) }
    }

    // MARK: - Failed

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(Palette.redSoft).frame(width: 76, height: 76)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundColor(Palette.red)
                }
                Text("اتصال برقرار نشد")
                    .font(AppFont.bold(20))
                    .foregroundColor(Palette.ink)
                if !model.deviceName.isEmpty {
                    Text(model.deviceName)
                        .font(AppFont.medium(13))
                        .foregroundColor(Palette.cyan)
                }
                Text(message)
                    .font(AppFont.regular(13.5))
                    .foregroundColor(Palette.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 480)
                HStack(spacing: 10) {
                    Button("تلاش دوباره") { model.retryLastConnection() }
                        .buttonStyle(PrimaryButtonStyle(height: 42))
                    Button("انتخاب دانگل دیگر") {
                        model.cancelConnect()
                    }
                    .buttonStyle(SecondaryButtonStyle(height: 42))
                    Button("لاگ تشخیصی") { model.showDiagnostics = true }
                        .buttonStyle(SecondaryButtonStyle(tint: Palette.cyan, height: 42))
                }
                .padding(.top, 6)
            }
            .padding(34)
            .frame(width: 620)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: Palette.navy.opacity(0.1), radius: 30, x: 0, y: 14)
            )
            Spacer()
        }
    }

    // MARK: - Helpers

    private func refreshDevices() {
        if ProcessInfo.processInfo.environment["PARSDIAG_SNAPSHOT_DEVICES"] == "1" {
            // Screenshot mode: show the user's dongle instead of whatever is paired on the build machine.
            bluetoothOn = true
            if let mock = IOBluetoothDevice(addressString: "00-10-CC-4F-36-03") {
                paired = [PairedItem(id: "00-10-CC-4F-36-03", name: "OBDII", device: mock)]
            }
            serial = []
            return
        }
        bluetoothOn = BluetoothRFCOMMTransport.bluetoothPoweredOn()
        let items = BluetoothRFCOMMTransport.pairedDevices().map { d -> PairedItem in
            let addr = d.addressString ?? UUID().uuidString
            return PairedItem(id: addr, name: d.name ?? "دستگاه بلوتوث", device: d)
        }
        paired = items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        serial = SerialTransport.availableDevices()
    }
}
