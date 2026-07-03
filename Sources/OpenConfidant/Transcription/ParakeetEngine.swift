import Foundation
import FluidAudio

/// Parakeet backend via FluidAudio (CoreML TDT). Uses the multilingual v3 model,
/// which auto-detects language, so the app's language setting is not forwarded.
///
/// NOTE: FluidAudio also declares a `Language` type; keep FluidAudio imports
/// confined to this file so it doesn't clash with the app's own `Language`.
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
    }

    func transcribe(samples: [Float], language: String?) async throws -> String {
        guard let manager else { throw TranscriptionError.notLoaded }
        guard !samples.isEmpty else { throw TranscriptionError.emptyAudio }

        // One-shot transcription: a fresh decoder state per call.
        var decoderState = try TdtDecoderState()
        let result = try await manager.transcribe(samples, decoderState: &decoderState, language: nil)
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
