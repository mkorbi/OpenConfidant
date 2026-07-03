import Foundation
import ServiceManagement

/// Wraps `SMAppService` to register OpenConfidant as a login item (macOS 13+).
///
/// Note: for the login item to persist reliably, run the app from a stable
/// location (e.g. /Applications) rather than a DerivedData build folder.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            NSLog("LaunchAtLogin: failed to \(enabled ? "register" : "unregister"): \(error)")
        }
    }
}
