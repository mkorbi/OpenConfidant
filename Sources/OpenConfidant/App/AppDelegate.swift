import AppKit

/// Minimal app delegate. The app is a menu-bar agent (also declared via
/// `LSUIElement` in Info.plist); we set `.accessory` explicitly so there's no
/// Dock icon and no default window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
