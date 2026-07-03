import Foundation
import Observation

/// Selects the active engine, lazily loads its model, and transcribes.
/// Shared across the app (menu-bar dictation and, later, the file queue).
@MainActor
@Observable
final class TranscriptionService {
    private let whisper = WhisperEngine()
    private let parakeet = ParakeetEngine()

    /// True while a model is being downloaded/loaded (first use of an engine).
    private(set) var isLoadingModel = false

    private func engine(for kind: TranscriptionEngineKind) -> TranscriptionEngine {
        switch kind {
        case .whisper:  return whisper
        case .parakeet: return parakeet
        }
    }

    /// Whether the given engine+model is already loaded (no download needed).
    func isLoaded(engine kind: TranscriptionEngineKind, model: String) -> Bool {
        engine(for: kind).loadedModel == model
    }

    /// Transcribe samples with the given configuration, loading the model first
    /// if necessary. `onStatus` reports human-readable progress for the UI.
    func transcribe(
        samples: [Float],
        engine kind: TranscriptionEngineKind,
        model: String,
        language: String,
        onStatus: ((String) -> Void)? = nil
    ) async throws -> String {
        let engine = try await prepared(kind: kind, model: model, onStatus: onStatus)
        onStatus?("Transcribing…")
        return try await engine.transcribe(samples: samples, language: requestedLanguage(language))
    }

    /// Transcribe an audio file directly (engine streams it — no full in-memory
    /// decode), loading the model first if necessary.
    func transcribeFile(
        url: URL,
        engine kind: TranscriptionEngineKind,
        model: String,
        language: String,
        onStatus: ((String) -> Void)? = nil
    ) async throws -> String {
        let engine = try await prepared(kind: kind, model: model, onStatus: onStatus)
        onStatus?("Transcribing…")
        return try await engine.transcribe(fileURL: url, language: requestedLanguage(language))
    }

    // MARK: Private

    private func prepared(
        kind: TranscriptionEngineKind,
        model: String,
        onStatus: ((String) -> Void)?
    ) async throws -> TranscriptionEngine {
        let engine = engine(for: kind)
        if engine.loadedModel != model {
            isLoadingModel = true
            defer { isLoadingModel = false }
            onStatus?("Preparing \(kind.displayName) model \"\(model)\" (first use downloads it)…")
            try await engine.load(model: model, progress: nil)
        }
        return engine
    }

    private func requestedLanguage(_ language: String) -> String? {
        language == SpokenLanguage.autoCode ? nil : language
    }
}
