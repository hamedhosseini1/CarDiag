import SwiftUI

// MARK: - Animated arc gauge

public struct ArcGauge: View {
    public let value: Double
    public let maxValue: Double
    public let display: String
    public let unit: String
    public let title: String
    public let icon: String
    public let accent: Color
    public var diameter: CGFloat = 224

    public init(value: Double, maxValue: Double, display: String, unit: String, title: String, icon: String, accent: Color = Palette.cyan, diameter: CGFloat = 224) {
        self.value = value
        self.maxValue = maxValue
        self.display = display
        self.unit = unit
        self.title = title
        self.icon = icon
        self.accent = accent
        self.diameter = diameter
    }

    private var fraction: CGFloat {
        CGFloat(min(1.0, max(0.0, value / max(maxValue, 1))))
    }

    private var ticks: [CGFloat] { (0..<13).map { CGFloat($0) / 12.0 } }

    public var body: some View {
        ZStack {
            // Tick marks around the arc
            ForEach(Array(ticks.enumerated()), id: \.offset) { _, t in
                Capsule()
                    .fill(t <= fraction * 1.0 ? accent.opacity(0.55) : Palette.stroke)
                    .frame(width: 2.5, height: t.truncatingRemainder(dividingBy: 0.25) < 0.01 || t == 1 ? 11 : 6)
                    .offset(y: -diameter / 2 + 7)
                    .rotationEffect(.degrees(135 + 270 * Double(t)))
            }

            // Track
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Palette.stroke.opacity(0.85), style: StrokeStyle(lineWidth: 15, lineCap: .round))
                .rotationEffect(.degrees(135))
                .frame(width: diameter - 40, height: diameter - 40)

            // Progress
            Circle()
                .trim(from: 0, to: 0.75 * fraction)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [accent.opacity(0.55), accent]),
                        center: .center,
                        startAngle: .degrees(135),
                        endAngle: .degrees(405)
                    ),
                    style: StrokeStyle(lineWidth: 15, lineCap: .round)
                )
                .rotationEffect(.degrees(135))
                .frame(width: diameter - 40, height: diameter - 40)
                .shadow(color: accent.opacity(0.35), radius: 8, x: 0, y: 0)
                .animation(.easeOut(duration: 0.35), value: fraction)

            // Center readout
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(accent)
                    .padding(.bottom, 2)
                Text(display)
                    .font(AppFont.bold(diameter > 200 ? 40 : 28))
                    .foregroundColor(Palette.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(unit)
                    .font(AppFont.medium(12))
                    .foregroundColor(Palette.muted)
                Text(title)
                    .font(AppFont.medium(12.5))
                    .foregroundColor(Palette.navy)
                    .padding(.top, 3)
            }
            .frame(width: diameter * 0.62)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(display) \(unit)")
    }
}

// MARK: - Animated Persian number

public struct AnimatedNumber: View, Animatable {
    public var value: Double
    public let format: (Double) -> String

    public var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    public init(value: Double, format: @escaping (Double) -> String) {
        self.value = value
        self.format = format
    }

    public var body: some View {
        Text(format(value))
            .monospacedDigit()
    }
}

// MARK: - Smooth sparkline

public struct SparklineShape: Shape {
    public var points: [Double]
    public var closed: Bool = false

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count >= 2, let minV = points.min(), let maxV = points.max() else {
            return path
        }
        let span = max(maxV - minV, 0.0001)
        let stepX = rect.width / CGFloat(points.count - 1)
        let mapped: [CGPoint] = points.enumerated().map { idx, v in
            let y = rect.maxY - CGFloat((v - minV) / span) * rect.height
            return CGPoint(x: rect.minX + CGFloat(idx) * stepX, y: y)
        }
        path.move(to: mapped[0])
        if mapped.count >= 3 {
            for i in 0..<(mapped.count - 1) {
                let p0 = mapped[max(i - 1, 0)]
                let p1 = mapped[i]
                let p2 = mapped[i + 1]
                let p3 = mapped[min(i + 2, mapped.count - 1)]
                let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6.0, y: p1.y + (p2.y - p0.y) / 6.0)
                let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6.0, y: p2.y - (p3.y - p1.y) / 6.0)
                path.addCurve(to: p2, control1: c1, control2: c2)
            }
        } else {
            path.addLine(to: mapped[1])
        }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

public struct MiniSparkline: View {
    public let points: [Double]
    public let accent: Color

    public init(points: [Double], accent: Color = Palette.cyan) {
        self.points = points
        self.accent = accent
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                if points.count >= 2 {
                    SparklineShape(points: points, closed: true)
                        .fill(
                            LinearGradient(
                                colors: [accent.opacity(0.28), accent.opacity(0.02)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                    SparklineShape(points: points)
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                } else {
                    Capsule()
                        .fill(Palette.stroke.opacity(0.6))
                        .frame(height: 2)
                        .frame(maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

// MARK: - Pulsing live dot

public struct PulsingDot: View {
    public let color: Color
    public var size: CGFloat = 9
    @State private var pulse = false
    @Environment(\.parsDiagReduceMotion) private var reduceMotion

    public init(color: Color = Palette.green, size: CGFloat = 9) {
        self.color = color
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.35))
                .frame(width: size * 2.1, height: size * 2.1)
                .scaleEffect(pulse ? 1.25 : 0.75)
                .opacity(pulse ? 0.15 : 0.8)
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - Staggered entrance helper

public struct EntranceModifier: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.parsDiagReduceMotion) private var reduceMotion
    @Environment(\.parsDiagSnapshot) private var snapshot

    public func body(content: Content) -> some View {
        if snapshot {
            content
        } else {
            content
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 16)
                .onAppear {
                    if reduceMotion {
                        shown = true
                    } else {
                        withAnimation(.easeOut(duration: 0.45).delay(Double(index) * 0.06)) {
                            shown = true
                        }
                    }
                }
        }
    }
}

public extension View {
    func entrance(_ index: Int) -> some View {
        modifier(EntranceModifier(index: index))
    }
}

// MARK: - Small labeled value (used in freeze frame & trip rows)

public struct StatTile: View {
    public let title: String
    public let value: String
    public let unit: String
    public let icon: String
    public let accent: Color

    public init(title: String, value: String, unit: String, icon: String, accent: Color = Palette.cyan) {
        self.title = title
        self.value = value
        self.unit = unit
        self.icon = icon
        self.accent = accent
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(accent)
                Text(title)
                    .font(AppFont.medium(11.5))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(AppFont.bold(19))
                    .foregroundColor(Palette.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(AppFont.medium(11))
                    .foregroundColor(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.background)
        )
    }
}
