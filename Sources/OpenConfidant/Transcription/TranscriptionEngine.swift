import Foundation

/// A speech-to-text backend. Concrete engines wrap their library (WhisperKit)
/// and keep the heavy import isolated to their own file.
protocol TranscriptionEngine: AnyObject {
    /// The model identifier currently loaded, or nil if none.
    var loadedModel: String? { get }

    /// Ensure `model` is downloaded and loaded. May be slow on first use
    /// (downloads weights). `progress` reports 0...1 where the library supports it.
    func load(model: String, progress: (@Sendable (Double) -> Void)?) async throws

    /// Transcribe an audio file into timestamped segments. `language` is an
    /// ISO 639-1 code, or nil to auto-detect. `progress` reports 0...1.
    func transcribe(fileURL: URL, language: String?, progress: (@Sendable (Double) -> Void)?) async throws -> Transcript

    /// Transcribe 16 kHz mono samples (used for live meeting chunks).
    /// Segment times are relative to the first sample.
    func transcribe(samples: [Float], language: String?) async throws -> Transcript
}

enum TranscriptionError: LocalizedError {
    case notLoaded

    var errorDescription: String? {
        switch self {
        case .notLoaded: return "The transcription model isn't loaded yet."
        }
    }
}
