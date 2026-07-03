import Foundation
import FluidAudio

/// Parakeet backend via FluidAudio (CoreML TDT). Uses the multilingual v3 model,
/// which auto-detects language, so the app's language setting is not forwarded.
///
/// NOTE: FluidAudio declares a `Language` type; the app's spoken-language type
/// is named `SpokenLanguage` to avoid the clash, so `Language` in this file
/// refers to FluidAudio's.
final class ParakeetEngine: TranscriptionEngine {
    private var manager: AsrManager?
    private(set) var loadedModel: String?

    func load(model: String, progress: (@Sendable (Double) -> Void)?) async throws {
        if manager != nil, loadedModel == model { return }

        // Downloads the requested Parakeet version if missing, then loads it.
        let models = try await AsrModels.downloadAndLoad(version: ParakeetModelStore.version(from: model))
        let manager = AsrManager()
        try await manager.loadModels(models)
        self.manager = manager
        loadedModel = model

        NotificationCenter.default.post(name: .modelDidLoad, object: nil, userInfo: [
            "engine": TranscriptionEngineKind.parakeet.rawValue,
            "model": model,
        ])
    }

    func transcribe(samples: [Float], language: String?) async throws -> String {
        guard let manager else { throw TranscriptionError.notLoaded }
        guard !samples.isEmpty else { throw TranscriptionError.emptyAudio }

        // One-shot transcription: a fresh decoder state per call.
        var decoderState = try TdtDecoderState()
        let result = try await manager.transcribe(samples, decoderState: &decoderState, language: fluidLanguage(language))
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func transcribe(fileURL: URL, language: String?) async throws -> String {
        guard let manager else { throw TranscriptionError.notLoaded }
        var decoderState = try TdtDecoderState()
        let result = try await manager.transcribe(fileURL, decoderState: &decoderState, language: fluidLanguage(language))
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Map an ISO 639-1 code to FluidAudio's `Language` (nil ⇒ auto-detect;
    /// unsupported codes also fall back to auto). `Language` here resolves to
    /// `FluidAudio.Language` — the app's spoken-language type is `SpokenLanguage`.
    private func fluidLanguage(_ code: String?) -> Language? {
        code.flatMap { Language(rawValue: $0) }
    }
}
