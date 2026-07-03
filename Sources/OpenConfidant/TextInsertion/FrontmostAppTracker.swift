import AppKit

/// Remembers the last app that was frontmost *other than* OpenConfidant, so a
/// transcript started from the menu bar (which makes us active) can still be
/// pasted into the app the user was actually working in.
@MainActor
final class FrontmostAppTracker {
    private(set) var lastExternalApp: NSRunningApplication?

    init() {
        let workspace = NSWorkspace.shared
        if let front = workspace.frontmostApplication, !isSelf(front) {
            lastExternalApp = front
        }
        workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      !self.isSelf(app) else { return }
                self.lastExternalApp = app
            }
        }
    }

    private func isSelf(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier == Bundle.main.bundleIdentifier
    }
}
