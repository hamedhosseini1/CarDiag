import SwiftUI

/// Settings tab: live chart window, saved protocol reset and about/info.
struct IOSSettingsView: View {
    @EnvironmentObject var model: IOSAppModel
    @AppStorage("cd_last_protocol") private var savedProtocol = 0
    @AppStorage("cd_chart_window") private var storedWindow = 60
    @State private var protocolCleared = false
    var onClose: (() -> Void)? = nil

    var body: some View {
        ScrollContainer {
            VStack(alignment: .leading, spacing: 14) {
                header
                displayCard
                connectionCard
                aboutCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .background(Palette.background)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            IconBadge(icon: "gearshape.fill", size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("تنظیمات")
                    .font(AppFont.bold(20))
                    .foregroundColor(Palette.ink)
                Text("نمایش، اتصال و اطلاعات برنامه")
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
            }
            Spacer(minLength: 0)
            if let onClose = onClose {
                Button("بستن") { onClose() }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.navy, height: 34))
            }
        }
    }

    // MARK: - Chart window

    private var displayCard: some View {
        settingsCard(title: "نمایش نمودار زنده", icon: "chart.xyaxis.line") {
            Text("تعداد نمونه‌های نگهداری‌شده برای نمودار زنده (هر نمونه حدود ۱ ثانیه):")
                .font(AppFont.regular(12))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Palette.cyan : Palette.background))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Connection

    private var connectionCard: some View {
        settingsCard(title: "اتصال", icon: "antenna.radiowaves.left.and.right") {
            VStack(alignment: .leading, spacing: 7) {
                Text("پروتکل موفق ذخیره‌شده:")
                    .font(AppFont.regular(12.5))
                    .foregroundColor(Palette.muted)
                if savedProtocol > 0 {
                    Chip("\(FaFormat.num("\(savedProtocol)")) • \(Elm327Protocol.protocolName(fromDPN: "A\(savedProtocol)"))", fg: Palette.navy, bg: Palette.cyanSoft)
                } else {
                    Chip("هنوز ذخیره نشده", fg: Palette.muted, bg: Palette.background)
                }
            }
            Text("برنامه در اتصال بعدی ابتدا همین پروتکل را امتحان می‌کند تا سریع‌تر وصل شود. اگر خودرو یا دانگل عوض شد، می‌توانید آن را پاک کنید.")
                .font(AppFont.regular(11.5))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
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
                        .font(AppFont.regular(11))
                        .foregroundColor(Palette.green)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - About

    private var aboutCard: some View {
        settingsCard(title: "درباره ParsDiag", icon: "info.circle.fill") {
            infoRow("نسخه", "۱٫۰٫۰ (iOS)")
            infoRow("پشتیبانی دانگل", "ELM327 — بلوتوث BLE و WiFi. بلوتوث کلاسیک SPP در آیفون پشتیبانی نمی‌شود (مگر MFi).")
            infoRow("پروتکل‌های OBD-II", "CAN، KWP2000، ISO 9141-2، J1850")
            infoRow("بانک کدهای فارسی", "\(FaFormat.num("\(model.dtcBank.count)")) عنوان")
            infoRow("سیستم عامل", "iOS 16 یا بالاتر")
            Text("ParsDiag نرم‌افزار آزاد است و تحت مجوز GPL-3.0 منتشر می‌شود.")
                .font(AppFont.regular(11.5))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
        }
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
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(AppFont.medium(12))
                .foregroundColor(Palette.muted)
                .frame(width: 96, alignment: .leading)
            Text(value)
                .font(AppFont.regular(12.5))
                .foregroundColor(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
