import SwiftUI
import AppKit

// MARK: - Diagnostics (traffic log)

struct DiagnosticsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var diagnostics: DiagnosticsModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.parsDiagSnapshot) private var snapshot
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.cyanSoft).frame(width: 36, height: 36)
                    Image(systemName: "terminal.fill").foregroundColor(Palette.cyan).font(.system(size: 15, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("لاگ تشخیصی")
                        .font(AppFont.bold(18))
                        .foregroundColor(Palette.ink)
                    Text("ترافیک رد و بدل‌شده بین ParsDiag، دانگل و ECU")
                        .font(AppFont.regular(11.5))
                        .foregroundColor(Palette.muted)
                }
                Spacer()
                Chip(model.verdict(), icon: "waveform.path.ecg", fg: Palette.navy, bg: Palette.cyanSoft)
            }

            ScrollContainer {
                VStack(alignment: .leading, spacing: 3) {
                    let lines = logLines
                    if lines.isEmpty {
                        Text("هنوز لاگی ثبت نشده است.")
                            .font(AppFont.regular(12))
                            .foregroundColor(Palette.muted)
                            .padding(14)
                    } else {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                                .foregroundColor(color(for: line))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0x0F172A)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.stroke, lineWidth: 1))

            HStack(spacing: 10) {
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(model.client.trafficLog, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "کپی شد" : "کپی لاگ")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(color: Palette.cyan, height: 38))

                Button {
                    model.client.clearTrafficLog()
                    diagnostics.revision &+= 1
                } label: {
                    Label("پاک کردن نمایش", systemImage: "eraser")
                }
                .buttonStyle(SecondaryButtonStyle(height: 38))

                Spacer()

                Button("بستن") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.navy, height: 38))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(minWidth: 700, minHeight: 540)
        .background(Palette.background)
    }

    private var logLines: [String] {
        _ = diagnostics.revision
        let all = model.client.trafficLog.components(separatedBy: .newlines).filter { !$0.isEmpty }
        return snapshot ? Array(all.suffix(16)) : all
    }

    private func color(for line: String) -> Color {
        if line.hasPrefix("→") { return Color(hex: 0x7DD3FC) }
        if line.hasPrefix("←") { return Color(hex: 0xA7F3D0) }
        if line.contains("خطا") || line.contains("ناموفق") || line.contains("پاسخ نداد") { return Color(hex: 0xFCA5A5) }
        if line.hasPrefix("—") { return Color(hex: 0xFCD34D) }
        return Color(hex: 0xE2E8F0)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.parsDiagSnapshot) private var snapshot
    @AppStorage("cd_last_protocol") private var savedProtocol = 0
    @AppStorage("cd_chart_window") private var storedWindow = 60
    @State private var protocolCleared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.cyanSoft).frame(width: 36, height: 36)
                    Image(systemName: "gearshape.fill").foregroundColor(Palette.cyan).font(.system(size: 15, weight: .semibold))
                }
                Text("تنظیمات")
                    .font(AppFont.bold(18))
                    .foregroundColor(Palette.ink)
                Spacer()
                Button("بستن") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(height: 34))
                    .keyboardShortcut(.cancelAction)
            }

            ScrollContainer {
                VStack(alignment: .leading, spacing: 14) {
                    // Display
                    settingsCard(title: "نمایش نمودار زنده", icon: "chart.xyaxis.line") {
                        Text("تعداد نمونه‌های نگهداری‌شده برای نمودار زنده (هر نمونه حدود ۱ ثانیه):")
                            .font(AppFont.regular(12))
                            .foregroundColor(Palette.muted)
                        HStack(spacing: 8) {
                            ForEach([30, 60, 90], id: \.self) { n in
                                let selected = model.chartWindow == n
                                Button {
                                    model.chartWindow = n
                                    storedWindow = n
                                    UserDefaults.standard.set(n, forKey: "cd_chart_window")
                                } label: {
                                    Text("\(FaFormat.num("\(n)")) نمونه")
                                        .font(AppFont.medium(12.5))
                                        .foregroundColor(selected ? .white : Palette.navy)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Palette.cyan : Palette.background))
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                    }

                    // Connection
                    settingsCard(title: "اتصال", icon: "antenna.radiowaves.left.and.right") {
                        HStack(spacing: 8) {
                            Text("پروتکل موفق ذخیره‌شده:")
                                .font(AppFont.regular(12.5))
                                .foregroundColor(Palette.muted)
                            if savedProtocol > 0 {
                                Chip("\(FaFormat.num("\(savedProtocol)")) • \(Elm327Protocol.protocolName(fromDPN: "A\(savedProtocol)"))", fg: Palette.navy, bg: Palette.cyanSoft)
                            } else {
                                Chip("هنوز ذخیره نشده", fg: Palette.muted, bg: Palette.background)
                            }
                            Spacer()
                        }
                        Text("برنامه در اتصال بعدی ابتدا همین پروتکل را امتحان می‌کند تا سریع‌تر وصل شود. اگر خودرو یا دانگل عوض شد، می‌توانید آن را پاک کنید.")
                            .font(AppFont.regular(11.5))
                            .foregroundColor(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 10) {
                            Button("پاک کردن پروتکل ذخیره‌شده") {
                                model.resetSavedProtocol()
                                savedProtocol = 0
                                protocolCleared = true
                            }
                            .buttonStyle(SecondaryButtonStyle(tint: Palette.red, height: 34))
                            .disabled(savedProtocol == 0)
                            .opacity(savedProtocol == 0 ? 0.45 : 1)
                            if protocolCleared {
                                Text("پاک شد؛ اتصال بعدی از ابتدا پروتکل را پیدا می‌کند.")
                                    .font(AppFont.regular(11.5))
                                    .foregroundColor(Palette.green)
                            }
                        }
                    }

                    // About
                    settingsCard(title: "درباره ParsDiag", icon: "info.circle.fill") {
                        infoRow("نسخه", "۱٫۰٫۰ (مک)")
                        infoRow("پشتیبانی دانگل", "ELM327 — بلوتوث کلاسیک (SPP)، بلوتوث BLE و USB سریال")
                        infoRow("پروتکل‌های OBD-II", "CAN، KWP2000، ISO 9141-2، J1850")
                        infoRow("بانک کدهای فارسی", "\(FaFormat.num("\(model.dtcBank.count)")) عنوان")
                        Text("ParsDiag نرم‌افزار آزاد است و تحت مجوز GPL-3.0 منتشر می‌شود.")
                            .font(AppFont.regular(11.5))
                            .foregroundColor(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 560, height: snapshot ? nil : 560)
        .background(Palette.background)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func settingsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.cyan)
                Text(title).font(AppFont.bold(14)).foregroundColor(Palette.ink)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16, radius: 16)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(AppFont.medium(12))
                .foregroundColor(Palette.muted)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(AppFont.regular(12.5))
                .foregroundColor(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
