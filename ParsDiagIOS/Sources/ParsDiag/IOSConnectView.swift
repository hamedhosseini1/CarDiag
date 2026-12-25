import SwiftUI
import CoreBluetooth

/// Observable wrapper around the CoreBluetooth BLE scanner (never touches CoreBluetooth in
/// snapshot mode, where it shows deterministic placeholder devices instead).
final class BLEModel: ObservableObject {
    struct Row: Identifiable {
        let id: UUID
        let name: String
        let detail: String
        let device: BLEDeviceInfo?
    }

    @Published var rows: [Row] = []
    @Published var state: CBManagerState = .unknown
    let scanner = BluetoothLEScanner()

    private let snapshotMode = ProcessInfo.processInfo.environment["PARSDIAG_SNAPSHOT"] != nil
    private let snapshotDevices = ProcessInfo.processInfo.environment["PARSDIAG_SNAPSHOT_DEVICES"] == "1"

    init() {
        scanner.onDevices = { [weak self] list in
            guard let self = self else { return }
            self.rows = list.map { Row(id: $0.id, name: $0.name, detail: $0.detail, device: $0) }
        }
        scanner.onState = { [weak self] s in
            self?.state = s
        }
        if snapshotMode {
            state = .poweredOn
            if snapshotDevices { rows = BLEModel.placeholderRows() }
        }
    }

    static func placeholderRows() -> [Row] {
        [
            Row(id: UUID(uuidString: "11111111-2222-3333-4444-555555555555") ?? UUID(),
                name: "OBDII-BLE", detail: "BLE • -54 dBm", device: nil),
            Row(id: UUID(uuidString: "66666666-7777-8888-9999-AAAAAAAAAAAA") ?? UUID(),
                name: "V-LINK-BLE", detail: "BLE • -68 dBm", device: nil),
        ]
    }

    func start() {
        if snapshotMode {
            state = .poweredOn
            if snapshotDevices && rows.isEmpty { rows = BLEModel.placeholderRows() }
            return
        }
        scanner.start()
    }

    func stop() {
        if !snapshotMode { scanner.stop() }
    }

    func rescan() {
        if snapshotMode {
            state = .poweredOn
            if snapshotDevices { rows = BLEModel.placeholderRows() }
            return
        }
        scanner.rescan()
    }

    var stateText: String {
        switch state {
        case .poweredOn: return "در حال جستجوی دانگل‌های BLE…"
        case .poweredOff: return "بلوتوث خاموش است."
        case .unauthorized: return "اجازه استفاده از بلوتوث داده نشده است."
        case .unsupported: return "این دستگاه از Bluetooth LE پشتیبانی نمی‌کند."
        default: return "آماده‌سازی بلوتوث…"
        }
    }
}

/// iPhone connection flow: demo mode, saved quick-connect, BLE dongle scanner, WiFi dongle
/// (IP/port) and an honest guide about the classic Bluetooth SPP limitation on iPhone.
struct IOSConnectView: View {
    @EnvironmentObject var model: IOSAppModel
    @StateObject private var ble = BLEModel()
    @AppStorage(IOSAppModel.wifiHostKey) private var wifiHost = "192.168.0.10"
    @AppStorage(IOSAppModel.wifiPortKey) private var wifiPort = "35000"
    @State private var wifiError: String?
    @State private var spin = false
    @Environment(\.parsDiagReduceMotion) private var reduceMotion
    @Environment(\.parsDiagSnapshot) private var snapshot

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
        .onAppear { ble.start() }
        .onDisappear { ble.stop() }
        .sheet(isPresented: $model.showDiagnostics) {
            IOSDiagnosticsView(onClose: { model.showDiagnostics = false })
                .environmentObject(model)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }

    // MARK: - Idle / device picker

    private var idleView: some View {
        ScrollContainer {
            VStack(spacing: 14) {
                brandHeader.entrance(0)
                if let saved = model.savedDevice {
                    savedCard(saved).entrance(1)
                }
                demoCard.entrance(2)
                bleCard.entrance(3)
                wifiCard.entrance(4)
                guideCard.entrance(5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 30)
        }
    }

    private var brandHeader: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.navy, Palette.cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 66, height: 66)
                    .shadow(color: Palette.cyan.opacity(0.35), radius: 14, x: 0, y: 8)
                Image(systemName: "car.side.fill")
                    .font(.system(size: 29, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text("ParsDiag")
                .font(.system(size: 32, weight: .heavy, design: .rounded))
                .foregroundColor(Palette.navy)
            Text("همراه هوشمند تشخیص خودرو")
                .font(AppFont.medium(14.5))
                .foregroundColor(Palette.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
    }

    private func savedCard(_ saved: IOSAppModel.SavedDevice) -> some View {
        HStack(spacing: 10) {
            IconBadge(icon: saved.icon, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text("آخرین اتصال: \(saved.name)")
                    .font(AppFont.medium(13))
                    .foregroundColor(Palette.ink)
                    .lineLimit(1)
                Text(saved.kindLabel + " • برای اتصال سریع بزنید")
                    .font(AppFont.regular(11))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Button("اتصال سریع") { model.connectSaved() }
                .buttonStyle(PrimaryButtonStyle(height: 34))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 0, radius: 16)
    }

    private var demoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                model.connectDemo()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.circle.fill")
                    Text("ورود به حالت نمایشی (بدون نیاز به دانگل)")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(color: Palette.cyan, height: 48))
            Text("حالت نمایشی یک خودروی شبیه‌سازی‌شده با داده‌های زنده، کدهای خطا و داده‌های لحظه ثبت خطا را نشان می‌دهد تا بتوانید همه امکانات برنامه را بدون دانگل امتحان کنید.")
                .font(AppFont.regular(11.5))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card(padding: 14, radius: 18)
    }

    // MARK: - BLE

    private var bleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                IconBadge(icon: "dot.radiowaves.left.and.right", size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("دانگل بلوتوث BLE")
                        .font(AppFont.bold(15))
                        .foregroundColor(Palette.ink)
                    Text("ELM327 با بلوتوث کم‌مصرف (BLE)")
                        .font(AppFont.regular(11))
                        .foregroundColor(Palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Button {
                    ble.rescan()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                        Text("جستجوی مجدد")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(height: 32))
            }
            if ble.state != .poweredOn {
                infoBanner(icon: "exclamationmark.triangle.fill", color: Palette.amber, bg: Palette.amberSoft,
                           title: ble.stateText,
                           text: "در صورت نیاز بلوتوث را روشن کنید و سپس «جستجوی مجدد» را بزنید.")
            }
            if ble.rows.isEmpty {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(ble.state == .poweredOn ? "در حال جستجوی دانگل‌های BLE نزدیک… (دانگل باید روشن باشد)" : ble.stateText)
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 8) {
                    ForEach(ble.rows) { row in
                        deviceRow(icon: "dot.radiowaves.left.and.right", title: row.name, subtitle: row.detail, badge: nil) {
                            if let d = row.device { model.connectBLE(d) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14, radius: 18)
    }

    private func deviceRow(icon: String, title: String, subtitle: String, badge: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Palette.cyanSoft)
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Palette.cyan)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.medium(13.5))
                    .foregroundColor(Palette.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let badge = badge {
                Chip(badge, fg: Palette.green, bg: Palette.greenSoft)
            }
            Button("اتصال", action: action)
                .buttonStyle(PrimaryButtonStyle(height: 32))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Palette.background))
    }

    // MARK: - WiFi

    private var wifiCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                IconBadge(icon: "wifi", size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text("دانگل WiFi (ELM327 WiFi)")
                        .font(AppFont.bold(15))
                        .foregroundColor(Palette.ink)
                    Text("اتصال مستقیم به هات‌اسپات WiFi دانگل")
                        .font(AppFont.regular(11))
                        .foregroundColor(Palette.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            Text("ابتدا در تنظیمات iPhone → Wi‑Fi به شبکه دانگل (مثلاً WiFi_OBDII یا V-LINK) وصل شوید. آدرس IP پیش‌فرض بیشتر دانگل‌ها ۱۹۲٫۱۶۸٫۰٫۱۰ و پورت ۳۵۰۰۰ است.")
                .font(AppFont.regular(11.5))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("آدرس IP / میزبان")
                        .font(AppFont.medium(11))
                        .foregroundColor(Palette.muted)
                    inputField(text: $wifiHost, placeholder: "192.168.0.10")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("پورت")
                        .font(AppFont.medium(11))
                        .foregroundColor(Palette.muted)
                    inputField(text: $wifiPort, placeholder: "35000")
                        .frame(width: 76)
                }
            }
            if let err = wifiError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11))
                    Text(err).font(AppFont.medium(11.5)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(Palette.red)
            }
            Button {
                connectWiFiFromFields()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wifi")
                    Text("اتصال به دانگل WiFi")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(color: Palette.navy, height: 44))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14, radius: 18)
    }

    @ViewBuilder
    private func inputField(text: Binding<String>, placeholder: String) -> some View {
        let value = text.wrappedValue
        let box = Group {
            if snapshot {
                // ImageRenderer cannot rasterize UIKit text fields; draw their value statically.
                Text(value.isEmpty ? placeholder : value)
                    .font(.system(size: 14.5, weight: .medium, design: .monospaced))
                    .foregroundColor(value.isEmpty ? Palette.muted : Palette.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, .leftToRight)
            } else {
                TextField(placeholder, text: text)
                    .font(.system(size: 14.5, weight: .medium, design: .monospaced))
                    .foregroundColor(Palette.ink)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .leftToRight)
                    #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    #endif
            }
        }
        box
            .padding(.horizontal, 10)
            .frame(height: 40)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.background))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Palette.stroke, lineWidth: 1))
    }

    private func connectWiFiFromFields() {
        let host = wifiHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            wifiError = "آدرس IP یا نام میزبان دانگل WiFi را وارد کنید."
            return
        }
        let portText = wifiPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = UInt16(portText), port > 0 else {
            wifiError = "شماره پورت باید عددی بین ۱ تا ۶۵۵۳۵ باشد."
            return
        }
        wifiError = nil
        model.connectWiFi(host: host, port: port)
    }

    // MARK: - Guide

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "list.number")
                    .foregroundColor(Palette.cyan)
                    .font(.system(size: 13, weight: .semibold))
                Text("راهنمای اتصال در آیفون")
                    .font(AppFont.bold(15))
                    .foregroundColor(Palette.ink)
                Spacer()
            }
            // Honest limitation note for iPhone (classic SPP dongles cannot be used by apps).
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(Palette.amber)
                    .font(.system(size: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("محدودیت مهم آیفون")
                        .font(AppFont.bold(12.5))
                        .foregroundColor(Palette.ink)
                    Text("آیفون اجازه استفاده از دانگل‌های بلوتوث کلاسیک (SPP) مانند دانگل OBDII معمولی را به برنامه‌ها نمی‌دهد (مگر مدل‌های دارای گواهی MFi). برای آیفون از دانگل ELM327 بلوتوث BLE یا WiFi استفاده کنید، یا حالت نمایشی را امتحان کنید.")
                        .font(AppFont.regular(11.5))
                        .foregroundColor(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.amberSoft))

            guideStep(number: "۱", title: "دانگل را وصل کنید",
                      text: "دانگل ELM327 را به پریز OBD-II خودرو (زیر داشبورد) وصل کنید و سوئیچ را باز کنید. چراغ دانگل باید روشن شود.")
            guideStep(number: "۲", title: "دانگل BLE را انتخاب کنید",
                      text: "بلوتوث آیفون را روشن کنید و در همین صفحه «جستجوی مجدد» را بزنید، سپس دانگل BLE را از فهرست انتخاب کنید. نیازی به جفت‌سازی دستی در تنظیمات نیست.")
            guideStep(number: "۳", title: "یا به دانگل WiFi وصل شوید",
                      text: "در تنظیمات iPhone → Wi‑Fi به هات‌اسپات دانگل وصل شوید (رمز معمولاً ۱۲۳۴۵۶۷۸۹ است)، سپس آدرس IP و پورت را وارد کرده و «اتصال به دانگل WiFi» را بزنید.")
            guideStep(number: "۴", title: "صبر کنید تا خودرو شناسایی شود",
                      text: "در اتصال اول جستجوی پروتکل ممکن است تا ۳۰ ثانیه طول بکشد؛ سپس پروتکل ذخیره می‌شود و اتصال‌های بعدی سریع‌تر هستند.")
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14, radius: 18)
    }

    private func guideStep(number: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(AppFont.bold(12.5))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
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

    // MARK: - Connecting

    private var connectingView: some View {
        ScrollContainer {
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Palette.cyanSoft, lineWidth: 6)
                        .frame(width: 92, height: 92)
                    Circle()
                        .trim(from: 0, to: 0.28)
                        .stroke(Palette.cyan, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .frame(width: 92, height: 92)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true }
                        }
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(Palette.navy)
                }
                VStack(spacing: 4) {
                    Text("در حال اتصال به \(model.deviceName)")
                        .font(AppFont.bold(18))
                        .foregroundColor(Palette.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.deviceDetail.isEmpty {
                        Text(model.deviceDetail)
                            .font(AppFont.regular(11.5))
                            .foregroundColor(Palette.muted)
                            .lineLimit(1)
                    }
                }
                Text(model.connectingStage)
                    .font(AppFont.medium(14))
                    .foregroundColor(Palette.cyan)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text("زمان سپری‌شده: \(FaFormat.num("\(model.connectSeconds)")) ثانیه")
                    .font(AppFont.regular(12))
                    .foregroundColor(Palette.muted)
                    .monospacedDigit()

                VStack(alignment: .leading, spacing: 4) {
                    let lines = recentLogLines
                    if lines.isEmpty {
                        Text("در حال آماده‌سازی ارتباط با دانگل…")
                            .font(AppFont.regular(11))
                            .foregroundColor(Palette.muted)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                .foregroundColor(Palette.muted)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.background))

                Text("در اتصال اول، جستجوی پروتکل ممکن است تا ۳۰ ثانیه طول بکشد. لطفاً صبر کنید…")
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button("لغو اتصال") { model.cancelConnect() }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.red, height: 40))
            }
            .frame(maxWidth: .infinity)
            .card(padding: 20, radius: 22)
            .padding(.horizontal, 16)
            .padding(.top, 56)
            .padding(.bottom, 30)
        }
    }

    private var recentLogLines: [String] {
        _ = model.logTick
        let lines = model.client.trafficLog.components(separatedBy: .newlines).filter { !$0.isEmpty }
        return lines.suffix(4).map { Elm327Protocol.compact($0, limit: 90) }
    }

    // MARK: - Failed

    private func failedView(_ message: String) -> some View {
        ScrollContainer {
            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(Palette.redSoft).frame(width: 72, height: 72)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundColor(Palette.red)
                }
                Text("اتصال برقرار نشد")
                    .font(AppFont.bold(20))
                    .foregroundColor(Palette.ink)
                if !model.deviceName.isEmpty {
                    Text(model.deviceName)
                        .font(AppFont.medium(13))
                        .foregroundColor(Palette.cyan)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                Text(message)
                    .font(AppFont.regular(13.5))
                    .foregroundColor(Palette.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    model.retryLastConnection()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("تلاش دوباره")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(height: 44))
                .padding(.top, 4)
                HStack(spacing: 10) {
                    Button("انتخاب دانگل دیگر") { model.cancelConnect() }
                        .buttonStyle(SecondaryButtonStyle(height: 42))
                        .frame(maxWidth: .infinity)
                    Button("لاگ تشخیصی") { model.showDiagnostics = true }
                        .buttonStyle(SecondaryButtonStyle(tint: Palette.cyan, height: 42))
                        .frame(maxWidth: .infinity)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .card(padding: 20, radius: 22)
            .padding(.horizontal, 16)
            .padding(.top, 56)
            .padding(.bottom, 30)
        }
    }
}
