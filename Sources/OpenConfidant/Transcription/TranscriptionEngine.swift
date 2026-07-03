import Foundation

/// A speech-to-text backend. Concrete engines wrap WhisperKit / FluidAudio and
/// keep their heavy library imports isolated to their own files.
protocol TranscriptionEngine: AnyObject {
    /// The model identifier currently loaded, or nil if none.
    var loadedModel: String? { get }

    /// Ensure `model` is downloaded and loaded. May be slow on first use
    /// (downloads weights). `progress` reports 0...1 where the library supports it.
    func load(model: String, progress: (@Sendable (Double) -> Void)?) async throws

    /// Transcribe 16 kHz mono Float samples. `language` is an ISO 639-1 code, or
    /// nil to auto-detect.
    func transcribe(samples: [Float], language: String?) async throws -> String

    /// Transcribe an audio file directly, letting the engine stream/decode it
    /// (avoids loading the whole file into memory). `language` as above.
    func transcribe(fileURL: URL, language: String?) async throws -> String
}

enum TranscriptionError: LocalizedError {
    case notLoaded
    case emptyAudio

    var errorDescription: String? {
        switch self {
        case .notLoaded:  return "The transcription model isn't loaded yet."
        case .emptyAudio: return "There was no audio to transcribe."
        }
    }
}
