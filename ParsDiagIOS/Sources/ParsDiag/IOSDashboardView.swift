import SwiftUI
import Charts

/// iPhone dashboard: compact single-column layout with adaptive gauges, live chart,
/// status, trip computer, supported parameter categories and readiness monitors.
struct IOSDashboardView: View {
    @EnvironmentObject var model: IOSAppModel
    @Environment(\.parsDiagSnapshot) private var snapshot

    private let hPad: CGFloat = 16

    var body: some View {
        ScrollContainer {
            VStack(spacing: 14) {
                header.entrance(0)
                if !model.vin.isEmpty || !model.supported.isEmpty {
                    chipRow.entrance(1)
                }
                heroCard.entrance(2)
                vitalsRow.entrance(3)
                chartCard.entrance(4)
                statusCard.entrance(5)
                tripCard.entrance(6)
                categoriesSection.entrance(7)
                readinessCard.entrance(8)
            }
            .padding(.horizontal, hPad)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("داشبورد زنده")
                    .font(AppFont.bold(22))
                    .foregroundColor(Palette.ink)
                Text(model.deviceName + (model.protocolName.isEmpty ? "" : " • " + model.protocolName))
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 6)
            HStack(spacing: 5) {
                PulsingDot(color: Palette.green, size: 8)
                Text("متصل")
                    .font(AppFont.medium(12))
                    .foregroundColor(Palette.green)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(Palette.greenSoft))
        }
    }

    /// Horizontal strip of chips; falls back to a plain HStack in static snapshots
    /// (ImageRenderer does not draw ScrollView content).
    @ViewBuilder
    private func hStrip<Content: View>(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) -> some View {
        if snapshot {
            HStack(spacing: spacing) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: spacing) { content() }
            }
        }
    }

    private var chipRow: some View {
        hStrip(spacing: 6) {
            if !model.vin.isEmpty {
                Chip("VIN: " + model.vin, icon: "number", fg: Palette.navy, bg: Palette.background)
            }
            Chip("\(FaFormat.num("\(model.supported.count)")) PID", icon: "cpu", fg: Palette.cyan, bg: Palette.cyanSoft)
            if model.isDemo {
                Chip("نمایشی", icon: "play.circle.fill", fg: Palette.violet, bg: Palette.violetSoft)
            }
        }
    }

    // MARK: - Hero gauges (adaptive diameter via GeometryReader)

    private var heroCard: some View {
        GeometryReader { geo in
            let d = min(164, max(120, (geo.size.width - 30) / 2))
            HStack(spacing: 8) {
                ArcGauge(
                    value: model.values[0x0C] ?? 0, maxValue: 8000,
                    display: FaFormat.value(0x0C, model.values[0x0C] ?? 0),
                    unit: "RPM", title: "دور موتور", icon: "engine.combustion.fill",
                    accent: Palette.cyan, diameter: d
                )
                Rectangle().fill(Palette.stroke).frame(width: 1, height: d * 0.72)
                ArcGauge(
                    value: model.values[0x0D] ?? 0, maxValue: 240,
                    display: FaFormat.value(0x0D, model.values[0x0D] ?? 0),
                    unit: "km/h", title: "سرعت خودرو", icon: "speedometer",
                    accent: Palette.blue, diameter: d
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 168)
        .card(padding: 10, radius: 18)
    }

    // MARK: - Vitals (coolant + battery)

    private var vitalsRow: some View {
        HStack(alignment: .top, spacing: 10) {
            vitalTile(
                pid: 0x05, title: "دمای مایع خنک‌کننده", icon: "thermometer.medium", accent: Palette.amber,
                value: model.values[0x05] ?? 0, unit: "°C"
            )
            vitalTile(
                pid: PID_BATTERY_VOLTAGE, title: "ولتاژ باتری", icon: "bolt.fill", accent: Palette.green,
                value: model.values[PID_BATTERY_VOLTAGE] ?? 0, unit: "V"
            )
        }
    }

    private func vitalTile(pid: Int, title: String, icon: String, accent: Color, value: Double, unit: String) -> some View {
        let hasValue = model.values[pid] != nil
        let points = (model.history[pid] ?? []).map { $0.value }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(accent.opacity(0.14)).frame(width: 26, height: 26)
                    Image(systemName: icon).font(.system(size: 11.5, weight: .bold)).foregroundColor(accent)
                }
                Text(title)
                    .font(AppFont.medium(11.5))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if hasValue {
                    AnimatedNumber(value: value) { FaFormat.value(pid, $0) }
                        .font(AppFont.bold(26))
                        .foregroundColor(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .animation(.easeOut(duration: 0.45), value: value)
                } else {
                    Text("—").font(AppFont.bold(26)).foregroundColor(Palette.muted.opacity(0.5))
                }
                Text(unit).font(AppFont.medium(12)).foregroundColor(Palette.muted)
                Spacer(minLength: 0)
            }
            MiniSparkline(points: points, accent: accent)
                .frame(height: 28)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 0, radius: 16)
    }

    // MARK: - Live chart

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

    private var chartCard: some View {
        let option = selectedOption
        let samples = Array((model.history[option.pid] ?? []).suffix(model.chartWindow))
        let tint = accent(for: option.pid)
        let current = model.values[option.pid]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SectionTitle("نمودار زنده", icon: "chart.xyaxis.line")
                if let v = current {
                    Chip("\(FaFormat.value(option.pid, v)) \(option.unit)", fg: tint, bg: tint.opacity(0.12))
                }
                Text("\(FaFormat.num("\(samples.count)")) نمونه")
                    .font(AppFont.regular(11))
                    .foregroundColor(Palette.muted)
                    .lineLimit(1)
            }

            if snapshot {
                // Static snapshots cannot rasterize horizontal ScrollViews: wrap the chips in two rows.
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(Array(ChartOptions.all.prefix(3))) { opt in chartChip(opt, selectedPid: option.pid, tint: tint) }
                    }
                    HStack(spacing: 6) {
                        ForEach(Array(ChartOptions.all.dropFirst(3))) { opt in chartChip(opt, selectedPid: option.pid, tint: tint) }
                    }
                }
                .padding(.vertical, 1)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ChartOptions.all) { opt in chartChip(opt, selectedPid: option.pid, tint: tint) }
                    }
                    .padding(.vertical, 1)
                }
            }

            ZStack {
                if samples.count >= 2 {
                    Chart {
                        ForEach(samples) { s in
                            AreaMark(
                                x: .value("زمان", s.time),
                                y: .value("مقدار", s.value)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(colors: [tint.opacity(0.34), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom)
                            )
                            LineMark(
                                x: .value("زمان", s.time),
                                y: .value("مقدار", s.value)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(tint)
                            .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                        }
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartYScale(domain: option.min...option.max)
                    .chartLegend(.hidden)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 24))
                            .foregroundColor(Palette.muted.opacity(0.45))
                        Text("در انتظار دریافت داده‌های زنده از خودرو…")
                            .font(AppFont.regular(12))
                            .foregroundColor(Palette.muted)
                    }
                }
            }
            .frame(height: 170)
            .overlay(alignment: .topLeading) {
                Text(FaFormat.num(option.max == 8000 ? "8000" : String(format: "%.0f", option.max)) + " " + option.unit)
                    .font(AppFont.regular(10.5))
                    .foregroundColor(Palette.muted.opacity(0.8))
                    .padding(.top, 4)
            }
        }
        .card(padding: 14, radius: 18)
    }

    private func chartChip(_ opt: ChartOption, selectedPid: Int, tint: Color) -> some View {
        let selected = opt.pid == selectedPid
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { model.chartPid = opt.pid }
        } label: {
            Text(opt.title)
                .font(AppFont.medium(12))
                .lineLimit(1)
                .foregroundColor(selected ? .white : Palette.navy)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? tint : Palette.background))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Status card

    private var statusCard: some View {
        let mil = model.readiness?.milOn ?? false
        let storedCount = model.report?.stored.count ?? 0
        let pendingCount = model.report?.pending.count ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle("وضعیت خودرو", icon: "checkmark.shield.fill")
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(mil ? Palette.redSoft : Palette.greenSoft).frame(width: 42, height: 42)
                    Image(systemName: mil ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(mil ? Palette.red : Palette.green)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(mil ? "چراغ چک موتور روشن است" : "چراغ چک موتور خاموش است")
                        .font(AppFont.bold(14))
                        .foregroundColor(Palette.ink)
                    Text("تعداد کدهای خطای گزارش‌شده توسط ECU: \(FaFormat.num("\(model.readiness?.dtcCount ?? 0)"))")
                        .font(AppFont.regular(11.5))
                        .foregroundColor(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Chip("ذخیره‌شده: \(FaFormat.num("\(storedCount)"))", fg: storedCount > 0 ? Palette.red : Palette.green, bg: storedCount > 0 ? Palette.redSoft : Palette.greenSoft)
                Chip("در انتظار: \(FaFormat.num("\(pendingCount)"))", fg: pendingCount > 0 ? Palette.amber : Palette.muted, bg: pendingCount > 0 ? Palette.amberSoft : Palette.background)
                if let r = model.readiness {
                    Chip(r.notReady.isEmpty ? "آمادگی کامل" : "\(FaFormat.num("\(r.notReady.count)")) مانیتور ناآماده",
                         fg: r.notReady.isEmpty ? Palette.green : Palette.amber,
                         bg: r.notReady.isEmpty ? Palette.greenSoft : Palette.amberSoft)
                }
                Spacer(minLength: 0)
            }
            .minimumScaleFactor(0.8)
            Button {
                model.tab = .codes
            } label: {
                HStack(spacing: 6) {
                    Text(model.report == nil ? "خواندن کدهای خطا" : "مشاهده کدهای خطا")
                    Image(systemName: "arrow.left")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(tint: Palette.navy, height: 38))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }

    // MARK: - Trip computer

    private var tripCard: some View {
        let columns = [
            GridItem(.flexible(), spacing: 10, alignment: .top),
            GridItem(.flexible(), spacing: 10, alignment: .top),
        ]
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle("کامپیوتر سفر", icon: "road.lanes")
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                StatTile(title: "مسافت طی‌شده", value: FaFormat.num(String(format: "%.1f", model.tripDistanceKm)), unit: "km", icon: "point.topleft.down.curvedto.point.bottomright.up", accent: Palette.cyan)
                StatTile(title: "زمان سفر", value: FaFormat.duration(model.tripTime), unit: "", icon: "clock.fill", accent: Palette.blue)
                StatTile(title: "میانگین سرعت", value: FaFormat.num(String(format: "%.0f", model.averageSpeed)), unit: "km/h", icon: "speedometer", accent: Palette.violet)
                StatTile(title: "مصرف میانگین", value: model.fuelPer100.map { FaFormat.num(String(format: "%.1f", $0)) } ?? "—", unit: "L/100km", icon: "fuelpump.fill", accent: Palette.amber)
                StatTile(title: "نرخ مصرف لحظه‌ای", value: model.fuelRateLph > 0 ? FaFormat.num(String(format: "%.2f", model.fuelRateLph)) : "—", unit: "L/h", icon: "flame.fill", accent: Palette.red)
                StatTile(title: "سوخت مصرف‌شده", value: FaFormat.num(String(format: "%.2f", model.tripFuelLiters)), unit: "L", icon: "drop.fill", accent: Palette.green)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }

    // MARK: - Parameter categories (single column on iPhone)

    private var categoriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("پارامترهای خودرو", icon: "square.grid.2x2.fill")
            Text("فقط پارامترهای پشتیبانی‌شده توسط ECU شما نمایش داده می‌شوند")
                .font(AppFont.regular(11.5))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            let cats = PidCatalog.availableCategories(supported: model.supported)
            if cats.isEmpty {
                Text("هنوز پارامترهای پشتیبانی‌شده از ECU خوانده نشده‌اند.")
                    .font(AppFont.regular(12.5))
                    .foregroundColor(Palette.muted)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.background))
            } else {
                ForEach(cats) { cat in
                    CategoryCard(category: cat, values: model.values)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Readiness

    private var readinessCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("وضعیت آمادگی مانیتورهای آلایندگی", icon: "leaf.fill")
            if let r = model.readiness {
                Chip(r.notReady.isEmpty ? "همه آماده‌اند" : "\(FaFormat.num("\(r.notReady.count)")) مورد ناآماده",
                     fg: r.notReady.isEmpty ? Palette.green : Palette.amber,
                     bg: r.notReady.isEmpty ? Palette.greenSoft : Palette.amberSoft)
            }
            if let r = model.readiness {
                if r.ready.isEmpty && r.notReady.isEmpty {
                    Text("این خودرو مانیتور آلایندگی قابل خواندن گزارش نکرد.")
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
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
        .card(padding: 16)
    }

    private func readyItems(_ r: Readiness) -> [(text: String, ready: Bool)] {
        r.ready.map { (text: $0, ready: true) } + r.notReady.map { (text: $0, ready: false) }
    }
}

// MARK: - Category card

struct CategoryCard: View {
    let category: PidCategory
    let values: [Int: Double]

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
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }
}

// MARK: - PID row

struct PidRow: View {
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
                    .minimumScaleFactor(0.78)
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
                            .animation(.easeOut(duration: 0.35), value: pct)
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
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ready ? Palette.greenSoft : Palette.amberSoft))
    }
}
