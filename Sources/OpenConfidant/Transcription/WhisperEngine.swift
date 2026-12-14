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

    func transcribe(fileURL: URL, language: String?, progress: (@Sendable (Double) -> Void)?) async throws -> Transcript {
        guard let whisperKit else { throw TranscriptionError.notLoaded }

        // VAD chunking splits long audio at pauses instead of fixed 30 s windows:
        // far fewer hallucinations on silence, and chunks decode in parallel.
        // nil language ⇒ WhisperKit auto-detects.
        let options = DecodingOptions(task: .transcribe, language: language, chunkingStrategy: .vad)

        // WhisperKit advances its `progress` once per chunk; poll it for the UI.
        let tracked = whisperKit.progress
        let poller: Task<Void, Never>? = progress.map { report in
            Task.detached {
                while !Task.isCancelled {
                    report(tracked.fractionCompleted)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
            }
        }
        defer { poller?.cancel() }

        // Note: WhisperKit loads the whole file into memory (~230 MB per hour of
        // audio) for the duration of this call.
        let results: [TranscriptionResult] = try await whisperKit.transcribe(
            audioPath: fileURL.path, decodeOptions: options)
        progress?(1)
        return Self.transcript(from: results)
    }

    func transcribe(samples: [Float], language: String?) async throws -> Transcript {
        guard let whisperKit else { throw TranscriptionError.notLoaded }
        let options = DecodingOptions(task: .transcribe, language: language, chunkingStrategy: .vad)
        let results: [TranscriptionResult] = try await whisperKit.transcribe(audioArray: samples, decodeOptions: options)
        return Self.transcript(from: results)
    }

    private static func transcript(from results: [TranscriptionResult]) -> Transcript {
        // With VAD chunking, segment times are already relative to the whole input.
        let segments = results
            .flatMap(\.segments)
            .sorted { $0.start < $1.start }
            .compactMap { segment -> TranscriptSegment? in
                let text = Self.clean(segment.text)
                guard !text.isEmpty else { return nil }
                return TranscriptSegment(start: TimeInterval(segment.start), end: TimeInterval(segment.end), text: text)
            }
        let language = results.first { !$0.language.isEmpty }?.language
        return Transcript(segments: segments, language: language)
    }

    /// Strip Whisper's special tokens (`<|0.00|>`, `<|endoftext|>`, …).
    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "<\\|[^|>]*\\|>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
