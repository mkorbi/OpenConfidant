import Foundation

extension Notification.Name {
    /// Posted after a transcription engine finishes loading a model (whether the
    /// user downloaded it explicitly or it downloaded on first use).
    ///
    /// userInfo: `"engine"` (TranscriptionEngineKind rawValue), `"model"` (String),
    /// and optionally `"path"` (String, the on-disk model folder).
    static let modelDidLoad = Notification.Name("io.koerbaecher.OpenConfidant.modelDidLoad")

    /// Posted when the global shortcut listener should try to (re)activate —
    /// e.g. after Accessibility access is granted during onboarding.
    static let shortcutsShouldReactivate = Notification.Name("io.koerbaecher.OpenConfidant.shortcutsShouldReactivate")
}
