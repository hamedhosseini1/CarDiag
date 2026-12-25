import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppFont.registerBundledFonts()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct ParsDiagApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("ParsDiag") {
            RootView()
                .environmentObject(model)
                .environmentObject(model.live)
                .environmentObject(model.categories)
                .environmentObject(model.trip)
                .environmentObject(model.diagnostics)
                .frame(minWidth: 1000, minHeight: 700)
                .background(Palette.background)
        }
        .defaultSize(width: 1240, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("خودرو") {
                Button("خواندن کدهای خطا") {
                    if model.state == .connected { model.readCodes() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("لاگ تشخیصی") { model.showDiagnostics = true }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Button("تنظیمات…") { model.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                Divider()
                Button("قطع اتصال") {
                    if model.state == .connected { model.disconnect() }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            }
        }
    }
}
