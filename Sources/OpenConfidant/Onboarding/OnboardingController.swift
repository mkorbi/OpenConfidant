import AppKit
import SwiftUI

/// Presents the first-run onboarding walkthrough in its own window. Uses an
/// `NSHostingController` so it can be shown from `AppDelegate` at launch and
/// reopened from the menu bar, independent of SwiftUI scene plumbing.
@MainActor
final class OnboardingController: NSObject, NSWindowDelegate {
    static let shared = OnboardingController()

    private var window: NSWindow?

    /// Show the walkthrough only if it hasn't been completed yet (first run).
    func showIfNeeded() {
        if !Preferences.shared.hasCompletedOnboarding {
            show()
        }
    }

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let root = OnboardingView(onFinish: { [weak self] in self?.window?.close() })
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Welcome to OpenConfidant"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 520, height: 600))
        window.center()
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Mark onboarding complete whether finished via the button or closed.
    func windowWillClose(_ notification: Notification) {
        Preferences.shared.hasCompletedOnboarding = true
    }
}
