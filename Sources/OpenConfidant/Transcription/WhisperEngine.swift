import Foundation
import WhisperKit

/// Whisper backend via WhisperKit (CoreML). Models are pulled from HuggingFace
/// (`argmaxinc/whisperkit-coreml`) on first load.
final class WhisperEngine: TranscriptionEngine {
    private var whisperKit: WhisperKit?
    private(set) var loadedModel: String?

    func load(model: String, progress: (@Sendable (Double) -> Void)?) async throws {
        if loadedModel == model, whisperKit != nil { return }

        // WhisperKit downloads the variant during init if it isn't cached.
        let config = WhisperKitConfig(model: model)
        let pipe = try await WhisperKit(config)
        whisperKit = pipe
        loadedModel = model
    }

    func transcribe(samples: [Float], language: String?) async throws -> String {
        guard let whisperKit else { throw TranscriptionError.notLoaded }
        guard !samples.isEmpty else { throw TranscriptionError.emptyAudio }

        let options = DecodingOptions(
            task: .transcribe,
            language: language          // nil ⇒ WhisperKit auto-detects
        )
        let results = try await whisperKit.transcribe(audioArray: samples, decodeOptions: options)
        return results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
