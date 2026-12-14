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

        // With auto-detect, pick the language once from the first ten minutes;
        // loading only that part keeps memory low.
        var resolved = language
        if resolved == nil,
           let head = try? AudioProcessor.loadAudio(fromPath: fileURL.path, startTime: 0, endTime: 600) {
            resolved = await detectLanguage(in: AudioProcessor.convertBufferToArray(buffer: head), using: whisperKit)
        }
        let options = Self.options(language: resolved)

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
        let resolved = language == nil ? await detectLanguage(in: samples, using: whisperKit) : language
        let options = Self.options(language: resolved)
        let results: [TranscriptionResult] = try await whisperKit.transcribe(audioArray: samples, decodeOptions: options)
        return Self.transcript(from: results)
    }

    // MARK: Language

    /// VAD chunking splits long audio at pauses instead of fixed 30 s windows:
    /// far fewer hallucinations on silence, and chunks decode in parallel.
    ///
    /// A nil language must also set `detectLanguage`: WhisperKit's default
    /// (prefill prompt on) skips detection and transcribes as English. That
    /// per-chunk detection is only the fallback when `detectLanguage(in:)`
    /// couldn't decide once for the whole recording.
    static func options(language: String?) -> DecodingOptions {
        DecodingOptions(task: .transcribe, language: language, detectLanguage: language == nil, chunkingStrategy: .vad)
    }

    /// The spoken language, detected once from the 30 s with the most speech,
    /// so the whole recording is transcribed in one language. nil when there's
    /// too little speech or the model can't detect languages (English-only).
    private func detectLanguage(in samples: [Float], using whisperKit: WhisperKit) async -> String? {
        guard let window = Self.mostSpeechWindow(in: samples) else { return nil }
        return try? await whisperKit.detectLangauge(audioArray: window).language
    }

    /// The 30 s stretch with the most speech (0.5 s frames above a quiet-room
    /// level), or nil if there are less than 2 s of speech.
    static func mostSpeechWindow(in samples: [Float], sampleRate: Int = 16_000) -> [Float]? {
        let frame = sampleRate / 2
        let windowFrames = 60 // 30 s
        let frameCount = samples.count / frame
        guard frameCount > 0 else { return nil }

        let speech: [Int] = (0..<frameCount).map { index in
            var sum: Float = 0
            for sample in samples[(index * frame)..<((index + 1) * frame)] { sum += sample * sample }
            return (sum / Float(frame)).squareRoot() > 0.01 ? 1 : 0
        }
        var best = 0, bestStart = 0, current = speech.prefix(windowFrames).reduce(0, +)
        best = current
        if frameCount > windowFrames {
            for start in 1...(frameCount - windowFrames) {
                current += speech[start + windowFrames - 1] - speech[start - 1]
                if current > best { best = current; bestStart = start }
            }
        }
        guard best >= 4 else { return nil }
        let lower = bestStart * frame
        let upper = min(samples.count, lower + windowFrames * frame)
        return Array(samples[lower..<upper])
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
    static func clean(_ text: String) -> String {
        let text = text.replacingOccurrences(of: "<\\|[^|>]*\\|>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A segment that is only a sound annotation ("[Musik]", "(Applaus)",
        // "*Musik*", "[BLANK_AUDIO]") is Whisper describing silence or noise.
        if text.range(of: #"^([\[(*][^\])*]*[\])*]\s*)+$"#, options: .regularExpression) != nil { return "" }
        // Subtitle credits Whisper invents on silence, mostly in German.
        let lower = text.lowercased()
        if lower.hasPrefix("untertitel im auftrag des zdf") || lower.hasPrefix("untertitel der amara.org")
            || lower.hasPrefix("untertitelung des zdf") || lower.hasPrefix("untertitel von stephanie geiges") {
            return ""
        }
        return text
    }
}
