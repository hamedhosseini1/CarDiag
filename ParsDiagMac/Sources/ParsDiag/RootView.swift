import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack(alignment: .top) {
            Palette.background.ignoresSafeArea()
            if model.state == .connected {
                connectedShell
                    .transition(.opacity)
            } else {
                ConnectView()
                    .transition(.opacity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .animation(.easeInOut(duration: 0.3), value: model.state == .connected)
        .sheet(isPresented: $model.showDiagnostics) {
            DiagnosticsView().environmentObject(model)
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView().environmentObject(model)
        }
    }

    private var connectedShell: some View {
        HStack(alignment: .top, spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                Group {
                    switch model.tab {
                    case .dashboard: DashboardView()
                    case .codes: CodesView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Palette.background)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(LinearGradient(colors: [Palette.cyan, Palette.cyan.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 38, height: 38)
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("ParsDiag")
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                    Text("نسخه مک")
                        .font(AppFont.regular(10.5))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 22)

            Text("منو")
                .font(AppFont.medium(10.5))
                .foregroundColor(.white.opacity(0.45))
                .padding(.horizontal, 20)
                .padding(.bottom, 8)

            ForEach(AppModel.Tab.allCases) { t in
                navButton(title: t.title, icon: t.icon, selected: model.tab == t) {
                    withAnimation(.easeInOut(duration: 0.2)) { model.tab = t }
                }
            }

            Text("ابزارها")
                .font(AppFont.medium(10.5))
                .foregroundColor(.white.opacity(0.45))
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 8)

            navButton(title: "لاگ تشخیصی", icon: "terminal.fill", selected: false) {
                model.showDiagnostics = true
            }
            navButton(title: "تنظیمات", icon: "gearshape.fill", selected: false) {
                model.showSettings = true
            }

            Spacer(minLength: 12)

            // Connection card
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    PulsingDot(color: Palette.green, size: 7)
                    Text("متصل به خودرو")
                        .font(AppFont.bold(12.5))
                        .foregroundColor(.white)
                    Spacer(minLength: 0)
                }
                Text(model.deviceName)
                    .font(AppFont.medium(12))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                Text(model.protocolName)
                    .font(AppFont.regular(10.5))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.vin.isEmpty {
                    Text("VIN: \(model.vin)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(Palette.cyan)
                        .environment(\.layoutDirection, .leftToRight)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Button {
                    model.disconnect()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.slash.fill").font(.system(size: 10, weight: .bold))
                        Text("قطع اتصال").font(AppFont.medium(12))
                    }
                    .foregroundColor(.white.opacity(0.9))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .frame(width: 232)
        .frame(maxHeight: .infinity)
        .background(
            LinearGradient(colors: [Palette.navy, Palette.navyDeep], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private func navButton(title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 20)
                Text(title)
                    .font(AppFont.medium(13.5))
                Spacer(minLength: 0)
            }
            .foregroundColor(selected ? .white : .white.opacity(0.72))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.14) : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(Palette.cyan).frame(width: 3, height: 18).offset(x: -4)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
