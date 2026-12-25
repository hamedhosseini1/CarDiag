import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Diagnostic traffic log between ParsDiag, the dongle and the ECU.
/// Used both as the "لاگ تشخیصی" tab and as a sheet from the connection-failed screen.
struct IOSDiagnosticsView: View {
    @EnvironmentObject var model: IOSAppModel
    @Environment(\.parsDiagSnapshot) private var snapshot
    var onClose: (() -> Void)? = nil
    @State private var copied = false

    var body: some View {
        ScrollContainer {
            VStack(alignment: .leading, spacing: 14) {
                header
                verdictChip
                logBox
                buttons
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
            IconBadge(icon: "terminal.fill", size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("لاگ تشخیصی")
                    .font(AppFont.bold(20))
                    .foregroundColor(Palette.ink)
                Text("ترافیک رد و بدل‌شده بین ParsDiag، دانگل و ECU")
                    .font(AppFont.regular(11.5))
                    .foregroundColor(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let onClose = onClose {
                Button("بستن") { onClose() }
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.navy, height: 34))
            }
        }
    }

    private var verdictChip: some View {
        HStack(spacing: 8) {
            Chip(model.verdict(), icon: "waveform.path.ecg", fg: Palette.navy, bg: Palette.cyanSoft)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Traffic log

    private var logLines: [String] {
        _ = model.logTick
        let all = model.client.trafficLog.components(separatedBy: .newlines).filter { !$0.isEmpty }
        if snapshot { return Array(all.suffix(16)) }
        return all
    }

    private var logBox: some View {
        Group {
            if snapshot {
                logContent
            } else {
                ScrollView {
                    logContent
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: snapshot ? nil : 430, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0x0F172A)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.stroke, lineWidth: 1))
    }

    private var logContent: some View {
        let lines = logLines
        return VStack(alignment: .leading, spacing: 3) {
            if lines.isEmpty {
                Text("هنوز لاگی ثبت نشده است.")
                    .font(AppFont.regular(12))
                    .foregroundColor(Color(hex: 0xE2E8F0).opacity(0.7))
                    .padding(6)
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

    private func color(for line: String) -> Color {
        if line.hasPrefix("→") { return Color(hex: 0x7DD3FC) }
        if line.hasPrefix("←") { return Color(hex: 0xA7F3D0) }
        if line.contains("خطا") || line.contains("ناموفق") || line.contains("پاسخ نداد") { return Color(hex: 0xFCA5A5) }
        if line.hasPrefix("—") { return Color(hex: 0xFCD34D) }
        return Color(hex: 0xE2E8F0)
    }

    // MARK: - Actions

    private var buttons: some View {
        HStack(spacing: 10) {
            Button {
                copyLog()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    Text(copied ? "کپی شد" : "کپی لاگ")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(color: Palette.cyan, height: 40))

            Button {
                model.client.clearTrafficLog()
                model.logTick &+= 1
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "eraser")
                    Text("پاک کردن نمایش")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle(height: 40))
        }
    }

    private func copyLog() {
        let text = model.client.trafficLog
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        #endif
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
    }
}
