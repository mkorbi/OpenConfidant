import AppKit
import SwiftUI

/// Opens the Settings window in front of other apps.
///
/// OpenConfidant runs as a menu-bar app (LSUIElement), so it isn't active
/// when you click in the menu bar; a plain `SettingsLink` opens the window
/// behind whatever app you were using. This activates the app and then
/// brings the window forward once SwiftUI has created it.
enum SettingsWindow {
    @MainActor
    static func open(with openSettings: OpenSettingsAction) {
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
        bringToFront()
    }

    /// For places outside a SwiftUI scene (no `openSettings` environment).
    @MainActor
    static func openFromAppKit() {
        NSApp.activate(ignoringOtherApps: true)
        if !NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }
        bringToFront()
    }

    @MainActor
    private static func bringToFront(attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if let window = NSApp.windows.first(where: isSettingsWindow) {
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            } else if attempt < 10 {
                bringToFront(attempt: attempt + 1)
            }
        }
    }

    private static func isSettingsWindow(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue == "com_apple_SwiftUI_Settings_window"
            || window.identifier?.rawValue.hasPrefix("com_apple_SwiftUI_Settings") == true
    }
}
