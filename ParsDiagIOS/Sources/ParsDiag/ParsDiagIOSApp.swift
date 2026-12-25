import SwiftUI

#if os(iOS)
import UIKit

/// Registers the bundled Vazirmatn fonts at launch (in addition to `UIAppFonts` in Info.plist).
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AppFont.registerBundledFonts()
        return true
    }
}
#endif

@main
struct ParsDiagIOSApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @StateObject private var model = IOSAppModel()

    var body: some Scene {
        WindowGroup {
            IOSRootView()
                .environmentObject(model)
                .preferredColorScheme(.light)
                .environment(\.layoutDirection, .rightToLeft)
                .background(Palette.background.ignoresSafeArea())
        }
    }
}
