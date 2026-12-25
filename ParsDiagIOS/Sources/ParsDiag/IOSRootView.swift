import SwiftUI

/// Root of the iOS app: while connected it shows a compact navy top bar with the dongle
/// status, a custom 4-tab bottom bar (داشبورد، کدهای خطا، لاگ تشخیصی، تنظیمات), and the
/// active tab content. Otherwise it shows the connection flow.
struct IOSRootView: View {
    @EnvironmentObject var model: IOSAppModel

    private var isConnected: Bool {
        if case .connected = model.state { return true }
        return false
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            if isConnected {
                connectedShell
                    .transition(.opacity)
            } else {
                IOSConnectView()
                    .transition(.opacity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .light)
        .animation(.easeInOut(duration: 0.25), value: isConnected)
    }

    // MARK: - Connected shell

    private var connectedShell: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch model.tab {
                case .dashboard:
                    IOSDashboardView()
                case .codes:
                    IOSCodesView()
                case .diagnostics:
                    IOSDiagnosticsView()
                case .settings:
                    IOSSettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar
        }
        .background(Palette.background)
    }

    private var topBar: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.cyan, Palette.cyan.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                Image(systemName: "car.side.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    PulsingDot(color: Palette.green, size: 6)
                    Text(model.deviceName)
                        .font(AppFont.bold(13.5))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                Text(model.protocolName.isEmpty ? "متصل به خودرو" : model.protocolName)
                    .font(AppFont.regular(10.5))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button {
                model.disconnect()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.slash.fill").font(.system(size: 10, weight: .bold))
                    Text("قطع اتصال").font(AppFont.medium(11.5))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.14)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [Palette.navy, Palette.navyDeep], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top)
        )
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(IOSAppModel.Tab.allCases) { tab in
                let selected = model.tab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { model.tab = tab }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16, weight: .semibold))
                        Text(tab.title)
                            .font(AppFont.medium(10.5))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                    .foregroundColor(selected ? Palette.cyan : Palette.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(selected ? Palette.cyanSoft.opacity(0.9) : Color.clear)
                    )
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 7)
        .padding(.bottom, 4)
        .background(
            Color.white
                .overlay(Rectangle().fill(Palette.stroke.opacity(0.8)).frame(height: 1), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}
