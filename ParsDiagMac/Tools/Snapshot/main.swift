import SwiftUI
import AppKit

// Offscreen screenshot generator for the ParsDiag Mac app.
// Build & run:
//   swiftc -parse-as-library Sources/ParsDiagCore/*.swift Sources/ParsDiag/*.swift \
//     Tools/Snapshot/Snapshot.swift -o build/Snapshot   (excluding ParsDiagApp.swift)
// Simpler: see scripts/snapshot.sh

let snapshotScale: CGFloat = 2

@MainActor
func renderImage<V: View>(_ view: V, width: CGFloat, height: CGFloat?) -> NSBitmapImageRep? {
    let base = view
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.colorScheme, .light)
        .environment(\.parsDiagReduceMotion, true)
        .environment(\.parsDiagSnapshot, true)
    let renderer = ImageRenderer(
        content: Group {
            if let h = height {
                base.frame(width: width, height: h)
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
    guard !clamped.isNull, let cropped = cg.cropping(to: clamped) else { return nil }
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
func seedHistory(_ model: AppModel) {
    // Seed plausible history so the live chart is populated in the screenshots.
    let now = Date()
    let configs: [(Int, (Double) -> Double)] = [
        (0x0C, { t in 1650 + 520 * sin(t * 0.55) + 140 * sin(t * 1.7) }),
        (0x0D, { t in 62 + 24 * sin(t * 0.55 - 0.5) + 6 * sin(t * 1.3) }),
        (0x05, { t in 88 + 2.4 * sin(t * 0.3) }),
        (0x04, { t in 38 + 15 * sin(t * 0.5) }),
        (0x11, { t in 24 + 11 * sin(t * 0.5) }),
        (0x0B, { t in 52 + 12 * sin(t * 0.5) }),
    ]
    let count = 60
    var snap = model.live.snapshot
    for (pid, fn) in configs {
        var samples: [LiveSample] = []
        for i in 0..<count {
            let t = Double(i) * 0.35
            samples.append(LiveSample(time: now.addingTimeInterval(-Double(count - 1 - i)), value: fn(t)))
        }
        snap.history[pid] = samples
    }
    model.live.snapshot = snap
    model.categories.values = snap.values
    var summary = TripSummary()
    summary.tripDistanceKm = 12.4
    summary.tripTime = 1086
    summary.tripMovingTime = 840
    summary.tripFuelLiters = 0.98
    summary.fuelRateLph = 3.1
    model.trip.summary = summary
}

@MainActor
func runSnapshots() async {
    let env = ProcessInfo.processInfo.environment
    let outDir = env["PARSDIAG_SNAPSHOT_DIR"] ?? "screenshots"
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    AppFont.registerBundledFonts()
    _ = NSApplication.shared

    let W: CGFloat = 1240
    let H: CGFloat = 860

    // 1. Connect screen
    setenv("PARSDIAG_SNAPSHOT_DEVICES", "1", 1)
    let connectModel = AppModel()
    if let rep = renderImage(RootView().environmentObject(connectModel).environmentObject(connectModel.live).environmentObject(connectModel.categories).environmentObject(connectModel.trip).environmentObject(connectModel.diagnostics), width: W, height: H) {
        writePNG(rep, to: outDir + "/01_connect.png")
    } else {
        print("render failed: connect")
    }

    // 2. Demo session
    let model = AppModel()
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
    // Wait for readiness, VIN and initial DTC read
    _ = await waitUntil(6) { model.readiness != nil && !model.vin.isEmpty }
    model.readCodes(silent: true)
    _ = await waitUntil(15) { model.report != nil && model.freezeFrame != nil }
    seedHistory(model)
    model.freezeForSnapshot()
    model.chartPid = 0x0C
    model.tab = .dashboard
    await pumpMain(0.8)

    // Full-height dashboard (natural height)
    if let full = renderImage(RootView().environmentObject(model).environmentObject(model.live).environmentObject(model.categories).environmentObject(model.trip).environmentObject(model.diagnostics), width: W, height: nil) {
        let fullH = CGFloat(full.pixelsHigh) / snapshotScale
        print("dashboard natural height: \(fullH)")
        if let top = cropRep(full, top: 0, height: H, width: W) { writePNG(top, to: outDir + "/02_dashboard_top.png") }
        if let mid = cropRep(full, top: 640, height: H, width: W) { writePNG(mid, to: outDir + "/03_dashboard_mid.png") }
        if let bottom = cropRep(full, top: max(0, fullH - H), height: H, width: W) { writePNG(bottom, to: outDir + "/04_dashboard_bottom.png") }
    }

    // 3. Codes tab (natural height)
    model.tab = .codes
    await pumpMain(0.8)
    if let full = renderImage(RootView().environmentObject(model).environmentObject(model.live).environmentObject(model.categories).environmentObject(model.trip).environmentObject(model.diagnostics), width: W, height: nil) {
        let fullH = CGFloat(full.pixelsHigh) / snapshotScale
        print("codes natural height: \(fullH)")
        if let top = cropRep(full, top: 0, height: H, width: W) { writePNG(top, to: outDir + "/05_codes_top.png") }
        if let bottom = cropRep(full, top: max(0, fullH - H), height: H, width: W) { writePNG(bottom, to: outDir + "/06_codes_bottom.png") }
    }

    // 4. Diagnostics sheet content
    if let rep = renderImage(DiagnosticsView().environmentObject(model).environmentObject(model.diagnostics), width: 700, height: 540) {
        writePNG(rep, to: outDir + "/07_diagnostics.png")
    }
    if let rep = renderImage(SettingsView().environmentObject(model), width: 560, height: nil) {
        writePNG(rep, to: outDir + "/08_settings.png")
    }

    model.disconnect()
    await pumpMain(0.4)
    print("done")
    exit(0)
}

Task { @MainActor in
    await runSnapshots()
}
RunLoop.main.run()
