import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.parsDiagSnapshot) private var snapshot

    var body: some View {
        Group {
            if snapshot {
                VStack(spacing: 18) { sections }
                    .padding(.horizontal, 22)
                    .padding(.top, 18)
                    .padding(.bottom, 30)
            } else {
                // LazyVStack is essential here: with an eager VStack, every 4 Hz live
                // update forced SwiftUI to lay out all ~45 parameter rows again,
                // burning a full CPU core even when the rows had not changed.
                ScrollView {
                    LazyVStack(spacing: 18) { sections }
                        .padding(.horizontal, 22)
                        .padding(.top, 18)
                        .padding(.bottom, 30)
                }
            }
        }
    }

    @ViewBuilder
    private var sections: some View {
        DashboardHeaderView(
            deviceName: model.deviceName,
            protocolName: model.protocolName,
            vin: model.vin,
            supportedCount: model.supported.count
        )
        .equatable()
        .entrance(0)
        HeroRowView()
            .entrance(1)
        ChartCardView()
            .entrance(2)
        InfoRowView()
            .entrance(3)
        CategoriesSectionView()
            .entrance(4)
        ReadinessCardView(readiness: model.readiness)
            .equatable()
            .entrance(5)
    }
}

// MARK: - Header

private struct DashboardHeaderView: View, Equatable {
    let deviceName: String
    let protocolName: String
    let vin: String
    let supportedCount: Int

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("داشبورد زنده")
                    .font(AppFont.bold(22))
                    .foregroundColor(Palette.ink)
                Text(deviceName + (protocolName.isEmpty ? "" : " • " + protocolName))
                    .font(AppFont.regular(12.5))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if !vin.isEmpty {
                    Chip("VIN: " + vin, fg: Palette.navy, bg: Palette.background)
                }
                Chip("\(FaFormat.num("\(supportedCount)")) PID", icon: "cpu", fg: Palette.cyan, bg: Palette.cyanSoft)
                HStack(spacing: 4) {
                    PulsingDot(color: Palette.green, size: 8)
                    Text("متصل")
                        .font(AppFont.medium(12))
                        .foregroundColor(Palette.green)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Palette.greenSoft))
            }
        }
    }
}

// MARK: - Hero gauges + vitals

private struct HeroRowView: View {
    @EnvironmentObject var live: LiveData

    var body: some View {
        let rpm = live.values[0x0C]
        let speed = live.values[0x0D]
        return HStack(alignment: .top, spacing: 16) {
            HStack(spacing: 6) {
                ArcGauge(
                    value: rpm ?? 0, maxValue: 8000,
                    display: FaFormat.value(0x0C, rpm ?? 0),
                    unit: "RPM", title: "دور موتور", icon: "engine.combustion.fill", accent: Palette.cyan, diameter: 214
                )
                .equatable()
                Rectangle().fill(Palette.stroke).frame(width: 1, height: 150)
                ArcGauge(
                    value: speed ?? 0, maxValue: 240,
                    display: FaFormat.value(0x0D, speed ?? 0),
                    unit: "km/h", title: "سرعت خودرو", icon: "speedometer", accent: Palette.blue, diameter: 214
                )
                .equatable()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .card(padding: 14)

            VStack(spacing: 12) {
                VitalTile(
                    pid: 0x05, title: "دمای مایع خنک‌کننده", icon: "thermometer.medium", accent: Palette.amber,
                    value: live.values[0x05], unit: "°C",
                    points: (live.history[0x05] ?? []).map { $0.value }
                )
                .equatable()
                VitalTile(
                    pid: PID_BATTERY_VOLTAGE, title: "ولتاژ باتری", icon: "bolt.fill", accent: Palette.green,
                    value: live.values[PID_BATTERY_VOLTAGE], unit: "V",
                    points: (live.history[PID_BATTERY_VOLTAGE] ?? []).map { $0.value }
                )
                .equatable()
            }
            .frame(width: 232)
        }
    }
}

private struct VitalTile: View, Equatable {
    let pid: Int
    let title: String
    let icon: String
    let accent: Color
    let value: Double?
    let unit: String
    let points: [Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(accent.opacity(0.14)).frame(width: 28, height: 28)
                    Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundColor(accent)
                }
                Text(title)
                    .font(AppFont.medium(12))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let value = value {
                    AnimatedNumber(value: value) { FaFormat.value(pid, $0) }
                        .font(AppFont.bold(30))
                        .foregroundColor(Palette.ink)
                } else {
                    Text("—").font(AppFont.bold(30)).foregroundColor(Palette.muted.opacity(0.5))
                }
                Text(unit).font(AppFont.medium(13)).foregroundColor(Palette.muted)
                Spacer(minLength: 0)
            }
            MiniSparkline(points: points, accent: accent)
                .frame(height: 34)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: 0, radius: 18)
    }
}

// MARK: - Live chart

private struct ChartCardView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var live: LiveData

    private var selectedOption: ChartOption {
        ChartOptions.all.first(where: { $0.pid == model.chartPid }) ?? ChartOptions.all[0]
    }

    private func accent(for pid: Int) -> Color {
        switch pid {
        case 0x0C: return Palette.cyan
        case 0x0D: return Palette.blue
        case 0x05: return Palette.amber
        case 0x04: return Palette.violet
        case 0x11: return Palette.green
        default: return Palette.navy
        }
    }

    var body: some View {
        let option = selectedOption
        let samples = Array((live.history[option.pid] ?? []).suffix(model.chartWindow))
        let tint = accent(for: option.pid)
        let current = live.values[option.pid]
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SectionTitle("نمودار زنده", icon: "chart.xyaxis.line")
                if let v = current {
                    Chip("\(FaFormat.value(option.pid, v)) \(option.unit)", fg: tint, bg: tint.opacity(0.12))
                }
            }
            HStack(spacing: 8) {
                ForEach(ChartOptions.all) { opt in
                    let selected = opt.pid == option.pid
                    Button {
                        model.chartPid = opt.pid
                    } label: {
                        Text(opt.title)
                            .font(AppFont.medium(12))
                            .foregroundColor(selected ? .white : Palette.navy)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(selected ? tint : Palette.background))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Text("\(FaFormat.num("\(samples.count)")) نمونه")
                    .font(AppFont.regular(11))
                    .foregroundColor(Palette.muted)
            }

            LiveChart(samples: samples, option: option, tint: tint)
                .equatable()
        }
        .card(padding: 18)
    }
}

private struct LiveChart: View, Equatable {
    let samples: [LiveSample]
    let option: ChartOption
    let tint: Color

    static func == (lhs: LiveChart, rhs: LiveChart) -> Bool {
        lhs.option == rhs.option && lhs.tint == rhs.tint && lhs.samples == rhs.samples
    }

    var body: some View {
        ZStack {
            if samples.count >= 2 {
                // Drawn directly with Canvas instead of Swift Charts: the chart has no
                // axes or legend, and the mark-based chart was the single most
                // expensive view to re-render on every live update.
                Canvas { context, size in
                    draw(in: &context, size: size)
                }
                .accessibilityHidden(true)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 26))
                        .foregroundColor(Palette.muted.opacity(0.45))
                    Text("در انتظار دریافت داده‌های زنده از خودرو…")
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                }
            }
        }
        .frame(height: 178)
        .overlay(alignment: .topLeading) {
            Text(FaFormat.num(option.max == 8000 ? "8000" : String(format: "%.0f", option.max)) + " " + option.unit)
                .font(AppFont.regular(10.5))
                .foregroundColor(Palette.muted.opacity(0.8))
                .padding(.top, 4)
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard let first = samples.first, let last = samples.last else { return }
        let t0 = first.time.timeIntervalSinceReferenceDate
        let t1 = last.time.timeIntervalSinceReferenceDate
        let spanT = max(t1 - t0, 0.0001)
        let lo = option.min
        let hi = max(option.max, option.min + 0.0001)
        let topPad: CGFloat = 8
        let chartHeight = max(size.height - topPad, 1)

        func point(_ s: LiveSample) -> CGPoint {
            let tx = (s.time.timeIntervalSinceReferenceDate - t0) / spanT
            let clamped = min(max(s.value, lo), hi)
            let ty = (clamped - lo) / (hi - lo)
            return CGPoint(
                x: CGFloat(tx) * size.width,
                y: topPad + chartHeight * CGFloat(1 - ty)
            )
        }

        var line = Path()
        var area = Path()
        let firstPoint = point(first)
        line.move(to: firstPoint)
        area.move(to: firstPoint)
        for s in samples.dropFirst() {
            let p = point(s)
            line.addLine(to: p)
            area.addLine(to: p)
        }
        let lastPoint = point(last)
        area.addLine(to: CGPoint(x: lastPoint.x, y: size.height))
        area.addLine(to: CGPoint(x: firstPoint.x, y: size.height))
        area.closeSubpath()

        if lastPoint.x > firstPoint.x {
            context.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [tint.opacity(0.34), tint.opacity(0.02)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(
                line,
                with: .color(tint),
                style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

// MARK: - Status + trip

private struct InfoRowView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var trip: TripData

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            StatusCardView(readiness: model.readiness, report: model.report)
                .equatable()
            TripCardView(summary: trip.summary)
                .equatable()
        }
    }
}

private struct StatusCardView: View, Equatable {
    let readiness: Readiness?
    let report: DtcReport?
    @EnvironmentObject var model: AppModel

    static func == (lhs: StatusCardView, rhs: StatusCardView) -> Bool {
        lhs.readiness == rhs.readiness && lhs.report == rhs.report
    }

    var body: some View {
        let mil = readiness?.milOn ?? false
        let storedCount = report?.stored.count ?? 0
        let pendingCount = report?.pending.count ?? 0
        return VStack(alignment: .leading, spacing: 13) {
            SectionTitle("وضعیت خودرو", icon: "checkmark.shield.fill")
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(mil ? Palette.redSoft : Palette.greenSoft).frame(width: 44, height: 44)
                    Image(systemName: mil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(mil ? Palette.red : Palette.green)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(mil ? "چراغ چک موتور روشن است" : "چراغ چک موتور خاموش است")
                        .font(AppFont.bold(14))
                        .foregroundColor(Palette.ink)
                    Text("تعداد کدهای خطای گزارش‌شده توسط ECU: \(FaFormat.num("\(readiness?.dtcCount ?? 0)"))")
                        .font(AppFont.regular(11.5))
                        .foregroundColor(Palette.muted)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Chip("ذخیره‌شده: \(FaFormat.num("\(storedCount)"))", fg: storedCount > 0 ? Palette.red : Palette.green, bg: storedCount > 0 ? Palette.redSoft : Palette.greenSoft)
                Chip("در انتظار: \(FaFormat.num("\(pendingCount)"))", fg: pendingCount > 0 ? Palette.amber : Palette.muted, bg: pendingCount > 0 ? Palette.amberSoft : Palette.background)
                if let r = readiness {
                    Chip(r.notReady.isEmpty ? "آمادگی کامل" : "\(FaFormat.num("\(r.notReady.count)")) مانیتور ناآماده",
                         fg: r.notReady.isEmpty ? Palette.green : Palette.amber,
                         bg: r.notReady.isEmpty ? Palette.greenSoft : Palette.amberSoft)
                }
            }
            Button {
                model.tab = .codes
            } label: {
                HStack(spacing: 6) {
                    Text(report == nil ? "خواندن کدهای خطا" : "مشاهده کدهای خطا")
                    Image(systemName: "arrow.left")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(tint: Palette.navy, height: 38))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }
}

private struct TripCardView: View, Equatable {
    let distance: String
    let time: String
    let avgSpeed: String
    let fuelPer100: String
    let fuelRate: String
    let fuelUsed: String

    init(summary: TripSummary) {
        distance = FaFormat.num(String(format: "%.1f", summary.tripDistanceKm))
        time = FaFormat.duration(summary.tripTime)
        avgSpeed = FaFormat.num(String(format: "%.0f", summary.averageSpeed))
        fuelPer100 = summary.fuelPer100.map { FaFormat.num(String(format: "%.1f", $0)) } ?? "—"
        fuelRate = summary.fuelRateLph > 0 ? FaFormat.num(String(format: "%.2f", summary.fuelRateLph)) : "—"
        fuelUsed = FaFormat.num(String(format: "%.2f", summary.tripFuelLiters))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("کامپیوتر سفر", icon: "road.lanes")
            HStack(spacing: 10) {
                StatTile(title: "مسافت طی‌شده", value: distance, unit: "km", icon: "point.topleft.down.curvedto.point.bottomright.up", accent: Palette.cyan)
                StatTile(title: "زمان سفر", value: time, unit: "", icon: "clock.fill", accent: Palette.blue)
                StatTile(title: "میانگین سرعت", value: avgSpeed, unit: "km/h", icon: "speedometer", accent: Palette.violet)
            }
            HStack(spacing: 10) {
                StatTile(title: "مصرف میانگین", value: fuelPer100, unit: "L/100km", icon: "fuelpump.fill", accent: Palette.amber)
                StatTile(title: "نرخ مصرف لحظه‌ای", value: fuelRate, unit: "L/h", icon: "flame.fill", accent: Palette.red)
                StatTile(title: "سوخت مصرف‌شده", value: fuelUsed, unit: "L", icon: "drop.fill", accent: Palette.green)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }
}

// MARK: - Parameter categories

private struct CategoriesSectionView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var categories: CategoryValues

    var body: some View {
        let cats = PidCatalog.availableCategories(supported: model.supported)
        let packed = Self.balancedColumns(cats)
        let values = categories.values
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle("پارامترهای خودرو", icon: "square.grid.2x2.fill")
                Text("فقط پارامترهای پشتیبانی‌شده توسط ECU شما نمایش داده می‌شوند")
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    ForEach(packed.0) { cat in
                        CategoryCard(category: cat, values: Self.slice(values, pids: cat.pids))
                            .equatable()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                VStack(spacing: 16) {
                    ForEach(packed.1) { cat in
                        CategoryCard(category: cat, values: Self.slice(values, pids: cat.pids))
                            .equatable()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    private static func slice(_ values: [Int: Double], pids: [PidDef]) -> [Int: Double] {
        var out: [Int: Double] = [:]
        out.reserveCapacity(pids.count)
        for def in pids {
            if let v = values[def.pid] { out[def.pid] = v }
        }
        return out
    }

    /// Packs category cards into two columns of roughly equal height (masonry style),
    /// so a short card never leaves a large empty gap next to a tall one.
    private static func balancedColumns(_ cats: [PidCategory]) -> ([PidCategory], [PidCategory]) {
        var first: [PidCategory] = []
        var second: [PidCategory] = []
        var h1 = 0.0
        var h2 = 0.0
        for c in cats {
            let height = Double(c.pids.count) * 42.0 + 72.0
            if h1 <= h2 {
                first.append(c)
                h1 += height
            } else {
                second.append(c)
                h2 += height
            }
        }
        return (first, second)
    }
}

// MARK: - Readiness

private struct ReadinessCardView: View, Equatable {
    let readiness: Readiness?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                SectionTitle("وضعیت آمادگی مانیتورهای آلایندگی", icon: "leaf.fill")
                if let r = readiness {
                    Chip(r.notReady.isEmpty ? "همه آماده‌اند" : "\(FaFormat.num("\(r.notReady.count)")) مورد ناآماده",
                         fg: r.notReady.isEmpty ? Palette.green : Palette.amber,
                         bg: r.notReady.isEmpty ? Palette.greenSoft : Palette.amberSoft)
                }
            }
            if let r = readiness {
                if r.ready.isEmpty && r.notReady.isEmpty {
                    Text("این خودرو مانیتور آلایندگی قابل خواندن گزارش نکرد.")
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(Array(readyItems(r).enumerated()), id: \.offset) { _, item in
                            ReadyChip(text: item.text, ready: item.ready)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("در حال خواندن وضعیت آمادگی از ECU…")
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    private func readyItems(_ r: Readiness) -> [(text: String, ready: Bool)] {
        r.ready.map { (text: $0, ready: true) } + r.notReady.map { (text: $0, ready: false) }
    }
}

// MARK: - Category card

private struct CategoryCard: View, Equatable {
    let category: PidCategory
    let values: [Int: Double]

    static func == (lhs: CategoryCard, rhs: CategoryCard) -> Bool {
        lhs.category.id == rhs.category.id && lhs.category.pids == rhs.category.pids && lhs.values == rhs.values
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.cyanSoft).frame(width: 30, height: 30)
                    Image(systemName: category.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Palette.cyan)
                }
                Text(category.title)
                    .font(AppFont.bold(14.5))
                    .foregroundColor(Palette.ink)
                Spacer()
                Text(FaFormat.num("\(category.pids.count)"))
                    .font(AppFont.medium(11))
                    .foregroundColor(Palette.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Palette.background))
            }
            VStack(spacing: 0) {
                ForEach(Array(category.pids.enumerated()), id: \.element.id) { idx, def in
                    if idx > 0 {
                        Divider().background(Palette.stroke.opacity(0.7))
                    }
                    PidRow(def: def, value: values[def.pid])
                        .equatable()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }
}

private struct PidRow: View, Equatable {
    let def: PidDef
    let value: Double?

    private var percent: Double? {
        guard let v = value else { return nil }
        switch def.pid {
        case 0x04, 0x11, 0x2F, 0x43, 0x45, 0x2D, 0x2E: return min(100, max(0, v))
        default: return nil
        }
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(def.name)
                    .font(AppFont.regular(12.5))
                    .foregroundColor(Palette.ink.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                if let v = value {
                    Text(FaFormat.value(def.pid, v))
                        .font(AppFont.bold(14))
                        .foregroundColor(Palette.navy)
                        .monospacedDigit()
                    if !def.unit.isEmpty {
                        Text(def.unit)
                            .font(AppFont.regular(11))
                            .foregroundColor(Palette.muted)
                    }
                } else {
                    Text("—")
                        .font(AppFont.bold(13))
                        .foregroundColor(Palette.muted.opacity(0.55))
                    if !def.unit.isEmpty {
                        Text(def.unit).font(AppFont.regular(11)).foregroundColor(Palette.muted.opacity(0.5))
                    }
                }
            }
            if let pct = percent {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.stroke.opacity(0.7))
                        Capsule().fill(LinearGradient(colors: [Palette.cyan.opacity(0.75), Palette.cyan], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, geo.size.width * CGFloat(pct / 100.0)))
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Readiness monitor chip

struct ReadyChip: View {
    let text: String
    let ready: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: ready ? "checkmark.circle.fill" : "clock.badge.exclamationmark.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(ready ? Palette.green : Palette.amber)
            Text(text)
                .font(AppFont.medium(12))
                .foregroundColor(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ready ? Palette.greenSoft : Palette.amberSoft))
    }
}
