import AppKit
import Foundation

// Draws the ParsDiag app icon (navy→cyan rounded square with a white car) into an .iconset folder.
// Usage: swift Tools/make_icon.swift <output.iconset>

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let entries: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

func drawIcon(px: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: px, height: px)
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high

    let s = CGFloat(px)
    // macOS icons leave a small transparent margin around the rounded square.
    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let radius = rect.width * 0.23
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Drop shadow
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedRed: 0.02, green: 0.12, blue: 0.2, alpha: 0.35)
    shadow.shadowBlurRadius = s * 0.035
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.02)
    shadow.set()
    NSColor(calibratedRed: 0.043, green: 0.231, blue: 0.376, alpha: 1).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Diagonal navy → cyan gradient
    if let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.043, green: 0.231, blue: 0.376, alpha: 1),
        NSColor(srgbRed: 0.055, green: 0.647, blue: 0.776, alpha: 1),
    ]) {
        gradient.draw(in: path, angle: -55)
    }

    // Soft highlight on the top edge
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let highlight = NSBezierPath(ovalIn: NSRect(x: -rect.width * 0.2, y: rect.height * 0.45, width: rect.width * 1.4, height: rect.height * 0.9))
    NSColor(calibratedWhite: 1, alpha: 0.09).setFill()
    highlight.fill()
    NSGraphicsContext.restoreGraphicsState()

    // White car symbol
    let config = NSImage.SymbolConfiguration(pointSize: s * 0.46, weight: .semibold)
    if let symbol = NSImage(systemSymbolName: "car.side.fill", accessibilityDescription: "ParsDiag")?.withSymbolConfiguration(config) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        let bounds = NSRect(origin: .zero, size: symbol.size)
        symbol.draw(in: bounds)
        NSColor.white.set()
        bounds.fill(using: .sourceAtop)
        tinted.unlockFocus()
        let w = symbol.size.width
        let h = symbol.size.height
        let target = NSRect(x: (s - w) / 2, y: (s - h) / 2 - s * 0.005, width: w, height: h)
        tinted.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (name, px) in entries {
    if let data = drawIcon(px: px) {
        let url = URL(fileURLWithPath: outDir).appendingPathComponent(name + ".png")
        try? data.write(to: url)
    } else {
        print("failed: \(name)")
    }
}
print("iconset written to \(outDir)")
