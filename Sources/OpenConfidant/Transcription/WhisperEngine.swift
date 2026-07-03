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

        var info: [String: Any] = [
            "engine": TranscriptionEngineKind.whisper.rawValue,
            "model": model,
        ]
        if let path = pipe.modelFolder?.path { info["path"] = path }
        NotificationCenter.default.post(name: .modelDidLoad, object: nil, userInfo: info)
    }

    func transcribe(samples: [Float], language: String?) async throws -> String {
        guard let whisperKit else { throw TranscriptionError.notLoaded }
        guard !samples.isEmpty else { throw TranscriptionError.emptyAudio }

        let results = try await whisperKit.transcribe(audioArray: samples, decodeOptions: options(language: language))
        return joinedText(results)
    }

    func transcribe(fileURL: URL, language: String?) async throws -> String {
        guard let whisperKit else { throw TranscriptionError.notLoaded }
        let results = try await whisperKit.transcribe(audioPath: fileURL.path, decodeOptions: options(language: language))
        return joinedText(results)
    }

    // nil language ⇒ WhisperKit auto-detects.
    private func options(language: String?) -> DecodingOptions {
        DecodingOptions(task: .transcribe, language: language)
    }

    private func joinedText(_ results: [TranscriptionResult]) -> String {
        results
            .map(\.text)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
