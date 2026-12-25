import SwiftUI
import AppKit

// Offscreen iPhone-size screenshot generator for the ParsDiag iOS app.
// Runs on the Mac build machine (macOS 13 SDK) by compiling the iOS core + iOS SwiftUI
// sources (everything except ParsDiagIOSApp.swift, which owns @main) together with this file:
//   swiftc -Onone Sources/ParsDiagCore/*.swift <ParsDiag/Sources except ParsDiagIOSApp.swift> \
//       Tools/Snapshot/main.swift -o build/Snapshot
// Screen size: 390 x 844 pt (iPhone 14 / 13 / 12 logical size), rendered @2x.

let snapshotW: CGFloat = 390
let snapshotH: CGFloat = 844
let snapshotScale: CGFloat = 2

@MainActor
func renderImage<V: View>(_ view: V, width: CGFloat, height: CGFloat?, snapshot: Bool, clip: Bool = false) -> NSBitmapImageRep? {
    let base = view
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .light)
        .environment(\.parsDiagReduceMotion, true)
        .environment(\.parsDiagSnapshot, snapshot)
        .environment(\.parsDiagSnapshotClip, clip)
    let renderer = ImageRenderer(
        content: Group {
            if let h = height {
                base.frame(width: width, height: h, alignment: .top)
            } else {
                base.frame(width: width)
            }
        }
    )
    renderer.scale = snapshotScale
    guard let cg = renderer.cgImage else { return nil }
    return NSBitmapImageRep(cgImage: cg)
}

func writePNG(_ rep: NSBitmapImageRep, to path: String) {
    guard let data = rep.representation(using: .png, properties: [:]) else {
        print("failed to encode \(path)")
        return
    }
    do {
        try data.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
    } catch {
        print("failed to write \(path): \(error)")
    }
}

func cropRep(_ rep: NSBitmapImageRep, top: CGFloat, height: CGFloat, width: CGFloat) -> NSBitmapImageRep? {
    guard let cg = rep.cgImage else { return nil }
    let rect = CGRect(x: 0, y: top * snapshotScale, width: width * snapshotScale, height: height * snapshotScale)
    let clamped = rect.intersection(CGRect(x: 0, y: 0, width: CGFloat(cg.width), height: CGFloat(cg.height)))
    guard !clamped.isNull, clamped.height > 0, let cropped = cg.cropping(to: clamped) else { return nil }
    return NSBitmapImageRep(cgImage: cropped)
}

@MainActor
func pumpMain(_ seconds: TimeInterval) async {
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
}

@MainActor
func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
    return condition()
}

@MainActor
func seedHistory(_ model: IOSAppModel) {
    // Synthetic live values and history so gauges, chart and sparklines are populated in screenshots.
    model.values[0x04] = 38
    model.values[0x05] = 88
    model.values[0x0B] = 52
    model.values[0x0C] = 1431
    model.values[0x0D] = 64
    model.values[0x0F] = 27
    model.values[0x11] = 24
    model.values[PID_BATTERY_VOLTAGE] = 14.1
    let now = Date()
    let configs: [(Int, (Double) -> Double)] = [
        (0x0C, { t in 1650 + 520 * sin(t * 0.55) + 140 * sin(t * 1.7) }),
        (0x0D, { t in 62 + 24 * sin(t * 0.55 - 0.5) + 6 * sin(t * 1.3) }),
        (0x05, { t in 88 + 2.4 * sin(t * 0.3) }),
        (0x04, { t in 38 + 15 * sin(t * 0.5) }),
        (0x11, { t in 24 + 11 * sin(t * 0.5) }),
        (0x0B, { t in 52 + 12 * sin(t * 0.5) }),
        (PID_BATTERY_VOLTAGE, { t in 14.05 + 0.12 * sin(t * 0.4) }),
    ]
    let count = 40
    for (pid, fn) in configs {
        var samples: [LiveSample] = []
        for i in 0..<count {
            let t = Double(i) * 0.35
            samples.append(LiveSample(time: now.addingTimeInterval(-Double(count - 1 - i) * 0.8), value: fn(t)))
        }
        model.history[pid] = samples
    }
    model.tripDistanceKm = 12.4
    model.tripMovingTime = 840
    model.tripFuelLiters = 0.98
    model.fuelRateLph = 3.1
}

@MainActor
func renderContent<V: View>(_ view: V, model: IOSAppModel, name: String, outDir: String, segments: Bool) {
    let wrapped = view.environmentObject(model).background(Palette.background)
    guard let full = renderImage(wrapped, width: snapshotW, height: nil, snapshot: true) else {
        print("render failed: \(name)")
        return
    }
    let fullH = CGFloat(full.pixelsHigh) / snapshotScale
    print("\(name) natural height: \(fullH)")
    writePNG(full, to: outDir + "/" + name + "_full.png")
    if segments && fullH > snapshotH {
        if let top = cropRep(full, top: 0, height: snapshotH, width: snapshotW) {
            writePNG(top, to: outDir + "/" + name + "_seg1.png")
        }
        if let mid = cropRep(full, top: snapshotH, height: snapshotH, width: snapshotW) {
            writePNG(mid, to: outDir + "/" + name + "_seg2.png")
        }
        if let bottom = cropRep(full, top: max(0, fullH - snapshotH), height: snapshotH, width: snapshotW) {
            writePNG(bottom, to: outDir + "/" + name + "_bottom.png")
        }
    }
}

@MainActor
func renderRoot(_ model: IOSAppModel, name: String, outDir: String) {
    if let rep = renderImage(IOSRootView().environmentObject(model), width: snapshotW, height: snapshotH, snapshot: true, clip: true) {
        writePNG(rep, to: outDir + "/" + name)
    } else {
        print("render failed: \(name)")
    }
}

@MainActor
func runSnapshots() async {
    let env = ProcessInfo.processInfo.environment
    let outDir = env["PARSDIAG_SNAPSHOT_DIR"] ?? "screenshots"
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    setenv("PARSDIAG_SNAPSHOT", "1", 1)
    setenv("PARSDIAG_SNAPSHOT_DEVICES", "1", 1)
    AppFont.registerBundledFonts()
    _ = NSApplication.shared

    // Deterministic defaults for the screenshots.
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: "cd_last_protocol")
    defaults.removeObject(forKey: "cd_chart_window")
    defaults.set("192.168.0.10", forKey: IOSAppModel.wifiHostKey)
    defaults.set("35000", forKey: IOSAppModel.wifiPortKey)
    let saved = IOSAppModel.SavedDevice(
        kind: "ble", name: "OBDII-BLE",
        identifier: "11111111-2222-3333-4444-555555555555", port: nil
    )
    if let data = try? JSONEncoder().encode(saved) {
        defaults.set(data, forKey: "cd_last_device")
    }

    // 1. Connect screen (not connected)
    let connectModel = IOSAppModel()
    renderRoot(connectModel, name: "01_connect.png", outDir: outDir)
    renderContent(IOSRootView(), model: connectModel, name: "01_connect", outDir: outDir, segments: false)

    // 2. Demo session
    let model = IOSAppModel()
    model.connectDemo()
    let connected = await waitUntil(25) {
        if case .connected = model.state { return model.values.count >= 24 }
        return false
    }
    print("demo connected: \(connected), values: \(model.values.count), protocol: \(model.protocolName), vin: \(model.vin)")
    if !connected {
        print("traffic log:\n" + model.client.trafficLog)
        exit(1)
    }
    _ = await waitUntil(6) { model.readiness != nil && !model.vin.isEmpty }
    model.readCodes(silent: true)
    let codesReady = await waitUntil(15) { model.report != nil && model.freezeFrame != nil }
    print("codes ready: \(codesReady), stored: \(model.report?.stored ?? []), vin: \(model.vin), readiness: \(model.readiness != nil)")
    seedHistory(model)
    model.chartPid = 0x0C
    model.tab = .dashboard
    await pumpMain(0.3)

    // Dashboard
    renderRoot(model, name: "02_dashboard_top.png", outDir: outDir)
    renderContent(IOSDashboardView(), model: model, name: "03_dashboard", outDir: outDir, segments: true)

    // Codes
    model.tab = .codes
    await pumpMain(0.25)
    renderRoot(model, name: "04_codes_top.png", outDir: outDir)
    renderContent(IOSCodesView(), model: model, name: "05_codes", outDir: outDir, segments: true)

    // Diagnostics
    model.tab = .diagnostics
    await pumpMain(0.25)
    renderRoot(model, name: "06_diagnostics.png", outDir: outDir)
    renderContent(IOSDiagnosticsView(), model: model, name: "06_diagnostics", outDir: outDir, segments: false)

    // Settings
    model.tab = .settings
    await pumpMain(0.25)
    renderRoot(model, name: "07_settings.png", outDir: outDir)
    renderContent(IOSSettingsView(), model: model, name: "07_settings", outDir: outDir, segments: false)

    // Connecting state
    let connectingModel = IOSAppModel()
    connectingModel.deviceName = "OBDII-BLE"
    connectingModel.deviceDetail = "BLE • -54 dBm"
    connectingModel.state = .connecting
    connectingModel.connectSeconds = 3
    renderRoot(connectingModel, name: "08_connecting.png", outDir: outDir)

    // Failed state
    let failedModel = IOSAppModel()
    failedModel.deviceName = "دانگل WiFi (192.168.0.10)"
    failedModel.state = .failed("دانگل WiFi در 192.168.0.10:35000 پاسخ نداد (پورت بسته است). بررسی کنید به هات‌اسپات WiFi دانگل وصل هستید و آدرس IP درست است.")
    renderRoot(failedModel, name: "09_failed.png", outDir: outDir)

    model.disconnect()
    await pumpMain(0.4)
    print("done")
    exit(0)
}

Task { @MainActor in
    await runSnapshots()
}
RunLoop.main.run()
