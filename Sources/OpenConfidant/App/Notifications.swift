import Foundation

extension Notification.Name {
    /// Posted after a transcription engine finishes loading a model (whether the
    /// user downloaded it explicitly or it downloaded on first use).
    ///
    /// userInfo: `"engine"` (TranscriptionEngineKind rawValue), `"model"` (String),
    /// and optionally `"path"` (String, the on-disk model folder).
    static let modelDidLoad = Notification.Name("io.koerbaecher.OpenConfidant.modelDidLoad")
}
