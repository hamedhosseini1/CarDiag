import SwiftUI

/// iPhone DTC screen: read/clear codes, summary cards, stored/pending/permanent sections
/// with Persian descriptions, freeze frame and readiness monitors.
struct IOSCodesView: View {
    @EnvironmentObject var model: IOSAppModel
    @State private var confirmClear = false

    var body: some View {
        ScrollContainer {
            VStack(spacing: 14) {
                header.entrance(0)
                if let err = model.codesError {
                    errorBanner(err).entrance(1)
                }
                if model.report == nil && model.codesLoading {
                    loadingCard
                } else if let report = model.report {
                    summaryList(report).entrance(1)
                    codeSections(report).entrance(2)
                    if let frame = model.freezeFrame {
                        freezeFrameCard(frame).entrance(3)
                    }
                    readinessCard.entrance(4)
                } else {
                    introCard.entrance(1)
                    readinessCard.entrance(2)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .alert("پاک کردن کدهای خطا", isPresented: $confirmClear) {
            Button("انصراف", role: .cancel) {}
            Button("پاک کردن", role: .destructive) { model.clearCodes() }
        } message: {
            Text("آیا مطمئن هستید؟ با این کار کدهای خطای ذخیره‌شده و در انتظار از حافظه ECU پاک می‌شوند و چراغ چک خاموش می‌شود. اطلاعات لحظه ثبت خطا (Freeze Frame) نیز از بین می‌رود. برای رفع واقعی مشکل، ابتدا علت هر کد را برطرف کنید.")
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("کدهای خطا")
                        .font(AppFont.bold(22))
                        .foregroundColor(Palette.ink)
                    Text(subtitle)
                        .font(AppFont.regular(11.5))
                        .foregroundColor(Palette.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if model.clearing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("در حال پاک کردن…")
                            .font(AppFont.medium(11.5))
                            .foregroundColor(Palette.muted)
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    model.readCodes()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text(model.codesLoading ? "در حال خواندن…" : "خواندن کدها")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle(tint: Palette.navy, height: 42))
                .disabled(model.codesLoading || model.clearing)

                Button {
                    confirmClear = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash.fill")
                        Text("پاک کردن کدها")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle(color: Palette.red, height: 42))
                .disabled(model.clearing || !hasClearableCodes)
                .opacity(model.clearing || !hasClearableCodes ? 0.45 : 1)
            }
        }
    }

    private var hasClearableCodes: Bool {
        guard let r = model.report else { return false }
        return !r.stored.isEmpty || !r.pending.isEmpty
    }

    private var subtitle: String {
        if let date = model.lastCodesRead {
            let f = DateFormatter()
            f.locale = Locale(identifier: "fa_IR")
            f.dateFormat = "HH:mm"
            let ecu = model.protocolName.isEmpty ? "—" : model.protocolName
            return "آخرین خواندن: \(FaFormat.num(f.string(from: date))) • ECU: \(ecu)"
        }
        return "خواندن، توضیح فارسی و پاک کردن کدهای خطا"
    }

    // MARK: - Banners / intro

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Palette.red).font(.system(size: 14))
            Text(text)
                .font(AppFont.medium(13))
                .foregroundColor(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.redSoft))
    }

    private var loadingCard: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.regular)
            VStack(alignment: .leading, spacing: 2) {
                Text("در حال خواندن کدهای خطا از ECU…")
                    .font(AppFont.medium(14))
                    .foregroundColor(Palette.ink)
                Text("کدهای ذخیره‌شده، در انتظار و دائمی خوانده می‌شوند.")
                    .font(AppFont.regular(12))
                    .foregroundColor(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(20)
        .card(padding: 0)
    }

    private var introCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Palette.cyanSoft).frame(width: 60, height: 60)
                Image(systemName: "stethoscope")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(Palette.cyan)
            }
            Text("هنوز کد خطایی خوانده نشده است")
                .font(AppFont.bold(16))
                .foregroundColor(Palette.ink)
                .multilineTextAlignment(.center)
            Text("با زدن دکمه «خواندن کدها»، برنامه کدهای ذخیره‌شده (Stored)، در انتظار (Pending) و دائمی (Permanent) را از ECU می‌خواند و توضیح فارسی هر کد را نشان می‌دهد.")
                .font(AppFont.regular(12.5))
                .foregroundColor(Palette.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                model.readCodes()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                    Text("خواندن کدهای خطا")
                }
            }
            .buttonStyle(PrimaryButtonStyle(height: 42))
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .card(padding: 0)
    }

    // MARK: - Summary (stacked single column for phone)

    private func summaryList(_ report: DtcReport) -> some View {
        VStack(spacing: 10) {
            summaryCard(title: "کدهای ذخیره‌شده", subtitle: "Stored — چراغ چک را روشن می‌کنند", count: report.stored.count, icon: "exclamationmark.triangle.fill", color: Palette.red, soft: Palette.redSoft)
            summaryCard(title: "کدهای در انتظار", subtitle: "Pending — در یک چرخه رانندگی تأیید می‌شوند", count: report.pending.count, icon: "hourglass", color: Palette.amber, soft: Palette.amberSoft)
            summaryCard(title: "کدهای دائمی", subtitle: "Permanent — تا رفع کامل مشکل باقی می‌مانند", count: report.permanent.count, icon: "lock.fill", color: Palette.violet, soft: Palette.violetSoft)
        }
    }

    private func summaryCard(title: String, subtitle: String, count: Int, icon: String, color: Color, soft: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(soft).frame(width: 42, height: 42)
                Image(systemName: icon).font(.system(size: 17, weight: .bold)).foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppFont.bold(13.5)).foregroundColor(Palette.ink)
                Text(subtitle).font(AppFont.regular(11)).foregroundColor(Palette.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Text(FaFormat.num("\(count)"))
                .font(AppFont.bold(26))
                .foregroundColor(count > 0 ? color : Palette.muted.opacity(0.5))
                .monospacedDigit()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 0, radius: 16)
    }

    // MARK: - Code lists

    private func codeSections(_ report: DtcReport) -> some View {
        VStack(spacing: 12) {
            codeSection(title: "کدهای ذخیره‌شده (Stored)", icon: "exclamationmark.triangle.fill", color: Palette.red, codes: report.stored, emptyText: "هیچ کد خطای ذخیره‌شده‌ای وجود ندارد.")
            codeSection(title: "کدهای در انتظار (Pending)", icon: "hourglass", color: Palette.amber, codes: report.pending, emptyText: "کد در انتظاری ثبت نشده است.")
            codeSection(title: "کدهای دائمی (Permanent)", icon: "lock.fill", color: Palette.violet, codes: report.permanent, emptyText: "کد دائمی ثبت نشده است.")
        }
    }

    private func codeSection(title: String, icon: String, color: Color, codes: [String], emptyText: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundColor(color)
                Text(title).font(AppFont.bold(14.5)).foregroundColor(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
                Text(FaFormat.num("\(codes.count)"))
                    .font(AppFont.medium(11))
                    .foregroundColor(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(color.opacity(0.12)))
                Spacer()
            }
            if codes.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(Palette.green)
                    Text(emptyText).font(AppFont.regular(12.5)).foregroundColor(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.background))
            } else {
                ForEach(codes, id: \.self) { code in
                    DtcCard(code: code, description: model.dtcBank.describe(code))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    // MARK: - Freeze frame

    private func freezeFrameCard(_ frame: FreezeFrame) -> some View {
        let order = [0x04, 0x05, 0x0B, 0x0C, 0x0D, 0x0F, 0x11]
        let keys = order.filter { frame.values[$0] != nil }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "snowflake")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Palette.cyan)
                Text("داده‌های لحظه ثبت خطا (Freeze Frame)")
                    .font(AppFont.bold(14.5))
                    .foregroundColor(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Chip(frame.dtc, icon: "exclamationmark.triangle.fill", fg: Palette.red, bg: Palette.redSoft)
            }
            Text("وضعیت خودرو در لحظه‌ای که کد خطای \(frame.dtc) ثبت شده است:")
                .font(AppFont.regular(12))
                .foregroundColor(Palette.muted)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 142), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(keys, id: \.self) { pid in
                    if let v = frame.values[pid] {
                        StatTile(
                            title: PidCatalog.name(pid),
                            value: FaFormat.value(pid, v),
                            unit: PidCatalog.unit(pid),
                            icon: "waveform.path.ecg",
                            accent: Palette.cyan
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    // MARK: - Readiness

    private var readinessCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("وضعیت آمادگی مانیتورها و چراغ چک", icon: "leaf.fill")
            if let r = model.readiness {
                Chip(r.milOn ? "چراغ چک: روشن" : "چراغ چک: خاموش",
                     icon: r.milOn ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                     fg: r.milOn ? Palette.red : Palette.green,
                     bg: r.milOn ? Palette.redSoft : Palette.greenSoft)
            }
            if let r = model.readiness {
                if r.ready.isEmpty && r.notReady.isEmpty {
                    Text("این خودرو مانیتور آلایندگی قابل خواندن گزارش نکرد.")
                        .font(AppFont.regular(12.5))
                        .foregroundColor(Palette.muted)
                } else {
                    if !r.notReady.isEmpty {
                        Text("برای عبور از آزمون آلایندگی (معاینه فنی)، خودرو را در شرایط استاندارد (چرخه رانندگی ترکیبی شهری و بزرگراهی) حرکت دهید تا همه مانیتورها آماده شوند.")
                            .font(AppFont.regular(12))
                            .foregroundColor(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(2)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(Array(readyItems(r).enumerated()), id: \.offset) { _, item in
                            ReadyChip(text: item.text, ready: item.ready)
                        }
                    }
                }
            } else {
                Text("پس از اتصال به خودرو، وضعیت آمادگی مانیتورها اینجا نمایش داده می‌شود.")
                    .font(AppFont.regular(12.5))
                    .foregroundColor(Palette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func readyItems(_ r: Readiness) -> [(text: String, ready: Bool)] {
        r.ready.map { (text: $0, ready: true) } + r.notReady.map { (text: $0, ready: false) }
    }
}

// MARK: - DTC card

struct DtcCard: View {
    let code: String
    let description: String

    private var color: Color {
        switch code.uppercased().first ?? "P" {
        case "P": return Palette.red
        case "C": return Palette.amber
        case "B": return Palette.violet
        case "U": return Palette.blue
        default: return Palette.navy
        }
    }

    private var soft: Color {
        switch code.uppercased().first ?? "P" {
        case "P": return Palette.redSoft
        case "C": return Palette.amberSoft
        case "B": return Palette.violetSoft
        case "U": return Palette.blueSoft
        default: return Palette.cyanSoft
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(code)
                        .font(AppFont.code(17))
                        .foregroundColor(color)
                        .environment(\.layoutDirection, .leftToRight)
                    Chip(DtcBank.systemLabel(code), fg: color, bg: soft)
                    Spacer(minLength: 0)
                }
                Text(description)
                    .font(AppFont.regular(13))
                    .foregroundColor(Palette.ink.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Palette.background))
    }
}
