import Foundation
import WhisperKit

/// Isolated WhisperKit model-download surface (keeps the WhisperKit import out
/// of the import-light ``ModelManager``).
enum WhisperModelStore {
    /// Download a Whisper variant to WhisperKit's default cache (the same
    /// location the runtime engine reads from). Returns the local folder URL.
    @discardableResult
    static func download(variant: String, progress: @escaping (Double) -> Void) async throws -> URL {
        try await WhisperKit.download(variant: variant, progressCallback: { p in
            progress(p.fractionCompleted)
        })
    }
}
