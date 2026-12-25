import SwiftUI
import CoreText

// MARK: - Environment

private struct ReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

private struct SnapshotKey: EnvironmentKey {
    static let defaultValue = false
}

private struct SnapshotClipKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// When true, entrance/stagger/pulse animations are skipped (also used for static snapshots).
    var parsDiagReduceMotion: Bool {
        get { self[ReduceMotionKey.self] }
        set { self[ReduceMotionKey.self] = newValue }
    }

    /// When true, scroll views render their full content inline (used by the offscreen screenshot tool).
    var parsDiagSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }

    /// When true (root-screen snapshots), the inline snapshot content is top-aligned and clipped
    /// to the height proposed by the parent, mimicking a phone viewport with the tab bars visible.
    var parsDiagSnapshotClip: Bool {
        get { self[SnapshotClipKey.self] }
        set { self[SnapshotClipKey.self] = newValue }
    }
}

/// A vertical scroll view that falls back to a plain stack while rendering static snapshots.
public struct ScrollContainer<Content: View>: View {
    @Environment(\.parsDiagSnapshot) private var snapshot
    @Environment(\.parsDiagSnapshotClip) private var clipSnapshot
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        if snapshot {
            if clipSnapshot {
                VStack(spacing: 0) { content }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()
            } else {
                VStack(spacing: 0) { content }
            }
        } else {
            ScrollView(showsIndicators: false) { content }
        }
    }
}

// MARK: - Palette (matches the Android ParsDiag app)

public enum Palette {
    public static let navy = Color(hex: 0x0B3B60)
    public static let navyDeep = Color(hex: 0x072A45)
    public static let cyan = Color(hex: 0x0EA5C6)
    public static let cyanSoft = Color(hex: 0xE0F4FA)
    public static let background = Color(hex: 0xF3F6FA)
    public static let card = Color.white
    public static let ink = Color(hex: 0x0F172A)
    public static let muted = Color(hex: 0x64748B)
    public static let stroke = Color(hex: 0xE2E8F0)
    public static let red = Color(hex: 0xDC2626)
    public static let redSoft = Color(hex: 0xFEE2E2)
    public static let green = Color(hex: 0x16A34A)
    public static let greenSoft = Color(hex: 0xDCFCE7)
    public static let amber = Color(hex: 0xD97706)
    public static let amberSoft = Color(hex: 0xFEF3C7)
    public static let violet = Color(hex: 0x7C3AED)
    public static let violetSoft = Color(hex: 0xEDE9FE)
    public static let blue = Color(hex: 0x2563EB)
    public static let blueSoft = Color(hex: 0xDBEAFE)
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

// MARK: - Fonts (Vazirmatn, bundled with the app)

public enum AppFont {
    /// Registers the bundled Vazirmatn fonts with CoreText. On iOS the same files are also
    /// listed under `UIAppFonts` in Info.plist, this call makes registration deterministic
    /// (and is what the macOS snapshot tool uses).
    public static func registerBundledFonts() {
        guard let dir = AppResources.directory else { return }
        let candidates = [dir, dir.appendingPathComponent("Fonts"), dir.appendingPathComponent("Resources")]
        for folder in candidates {
            for name in ["vazirmatn_regular", "vazirmatn_medium", "vazirmatn_bold"] {
                let url = folder.appendingPathComponent(name + ".ttf")
                if FileManager.default.fileExists(atPath: url.path) {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                }
            }
        }
    }

    public static func regular(_ size: CGFloat) -> Font {
        Font.custom("Vazirmatn-Regular", size: size)
    }

    public static func medium(_ size: CGFloat) -> Font {
        Font.custom("Vazirmatn-Medium", size: size)
    }

    public static func bold(_ size: CGFloat) -> Font {
        Font.custom("Vazirmatn-Bold", size: size)
    }

    /// Latin digits / codes (VIN, DTC codes, protocol names) in a monospaced-friendly style.
    public static func code(_ size: CGFloat) -> Font {
        Font.system(size: size, weight: .semibold, design: .rounded)
    }
}

// MARK: - Resource lookup (inside the iOS .app bundle, or from source on the Mac build machine)

public enum AppResources {
    public static var directory: URL? {
        if let env = ProcessInfo.processInfo.environment["PARSDIAG_RESOURCES"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        let fm = FileManager.default
        // Inside the app bundle (iOS flattens resources to the bundle root; Xcode may keep a Resources folder).
        if let res = Bundle.main.resourceURL {
            if fm.fileExists(atPath: res.appendingPathComponent("codes_fa.properties").path) {
                return res
            }
            let resFolder = res.appendingPathComponent("Resources")
            if fm.fileExists(atPath: resFolder.appendingPathComponent("codes_fa.properties").path) {
                return resFolder
            }
            let fonts = res.appendingPathComponent("Fonts")
            if fm.fileExists(atPath: fonts.appendingPathComponent("codes_fa.properties").path) {
                return fonts
            }
        }
        // Running from source (snapshot tool / tests on the Mac build machine).
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        for rel in ["Resources", "Sources/ParsDiag/Resources"] {
            let candidate = cwd.appendingPathComponent(rel)
            if fm.fileExists(atPath: candidate.appendingPathComponent("codes_fa.properties").path) {
                return candidate
            }
        }
        return Bundle.main.resourceURL
    }

    public static func loadDtcBank() -> DtcBank {
        guard let dir = directory else { return .fallback }
        let url = dir.appendingPathComponent("codes_fa.properties")
        if FileManager.default.fileExists(atPath: url.path) {
            let bank = DtcBank(contentsOf: url)
            if bank.count > 100 { return bank }
        }
        return .fallback
    }
}

// MARK: - Reusable styling

public struct CardBackground: ViewModifier {
    var padding: CGFloat = 18
    var radius: CGFloat = 18

    public func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Palette.card)
                    .shadow(color: Palette.navy.opacity(0.06), radius: 14, x: 0, y: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Palette.stroke.opacity(0.9), lineWidth: 1)
            )
    }
}

public extension View {
    func card(padding: CGFloat = 18, radius: CGFloat = 18) -> some View {
        modifier(CardBackground(padding: padding, radius: radius))
    }
}

/// Small rounded label ("chip").
public struct Chip: View {
    public let text: String
    public var icon: String? = nil
    public var fg: Color = Palette.navy
    public var bg: Color = Palette.cyanSoft

    public init(_ text: String, icon: String? = nil, fg: Color = Palette.navy, bg: Color = Palette.cyanSoft) {
        self.text = text
        self.icon = icon
        self.fg = fg
        self.bg = bg
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let icon = icon {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
            }
            Text(text).font(AppFont.medium(11.5))
        }
        .foregroundColor(fg)
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(Capsule().fill(bg))
    }
}

/// Primary call-to-action button used across the app.
public struct PrimaryButtonStyle: ButtonStyle {
    public var color: Color = Palette.cyan
    public var height: CGFloat = 44
    public init(color: Color = Palette.cyan, height: CGFloat = 44) {
        self.color = color
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.bold(14))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: height)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(configuration.isPressed ? 0.82 : 1))
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

public struct SecondaryButtonStyle: ButtonStyle {
    public var tint: Color = Palette.navy
    public var height: CGFloat = 40
    public init(tint: Color = Palette.navy, height: CGFloat = 40) {
        self.tint = tint
        self.height = height
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.medium(13))
            .foregroundColor(tint)
            .padding(.horizontal, 16)
            .frame(minHeight: height)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(configuration.isPressed ? Palette.cyanSoft.opacity(0.9) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Palette.stroke, lineWidth: 1)
            )
    }
}

/// Section title used above cards.
public struct SectionTitle: View {
    public let title: String
    public var icon: String? = nil

    public init(_ title: String, icon: String? = nil) {
        self.title = title
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: 8) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Palette.cyan)
            }
            Text(title)
                .font(AppFont.bold(15))
                .foregroundColor(Palette.ink)
            Spacer(minLength: 0)
        }
    }
}

/// Small tinted icon tile used in screen headers and cards.
public struct IconBadge: View {
    public let icon: String
    public var color: Color = Palette.cyan
    public var bg: Color = Palette.cyanSoft
    public var size: CGFloat = 36

    public init(icon: String, color: Color = Palette.cyan, bg: Color = Palette.cyanSoft, size: CGFloat = 36) {
        self.icon = icon
        self.color = color
        self.bg = bg
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(bg)
                .frame(width: size, height: size)
            Image(systemName: icon)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundColor(color)
        }
    }
}
