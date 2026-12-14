import Foundation
import Observation

/// Selects the active engine, lazily loads its model, and transcribes.
/// Shared by dictation and the file queue.
@MainActor
@Observable
final class TranscriptionService {
    private let whisper = WhisperEngine()

    /// True while a model is being downloaded/loaded (first use of an engine).
    private(set) var isLoadingModel = false

    /// Dictation and the file queue share one model instance, so transcriptions
    /// run one at a time, chained through this task.
    private var lastJob: Task<Void, Never>?
    private var jobsInFlight = 0

    private func engine(for kind: TranscriptionEngineKind) -> TranscriptionEngine {
        switch kind {
        case .whisper: return whisper
        }
    }

    /// Whether the given engine+model is already loaded (no download needed).
    func isLoaded(engine kind: TranscriptionEngineKind, model: String) -> Bool {
        engine(for: kind).loadedModel == model
    }

    /// Transcribe an audio file, loading the model first if necessary.
    /// `onStatus` reports human-readable steps; `onProgress` reports 0...1.
    func transcribeFile(
        url: URL,
        engine kind: TranscriptionEngineKind,
        model: String,
        language: String,
        onStatus: ((String) -> Void)? = nil,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> Transcript {
        if jobsInFlight > 0 { onStatus?("Waiting for another transcription to finish…") }
        jobsInFlight += 1
        defer { jobsInFlight -= 1 }

        var report: (@Sendable (Double) -> Void)?
        if let onProgress {
            report = { fraction in Task { @MainActor in onProgress(fraction) } }
        }

        let previous = lastJob
        let job = Task { () async throws -> Transcript in
            await previous?.value
            let engine = try await self.prepared(kind: kind, model: model, onStatus: onStatus)
            onStatus?("Transcribing…")
            return try await engine.transcribe(
                fileURL: url,
                language: self.requestedLanguage(language),
                progress: report)
        }
        lastJob = Task { _ = try? await job.value }
        return try await job.value
    }

    /// Transcribe raw 16 kHz mono samples (a live meeting chunk), queued
    /// behind any other transcription. `language` is a code or `SpokenLanguage.autoCode`.
    func transcribeSamples(
        _ samples: [Float],
        engine kind: TranscriptionEngineKind,
        model: String,
        language: String
    ) async throws -> Transcript {
        jobsInFlight += 1
        defer { jobsInFlight -= 1 }
        let previous = lastJob
        let job = Task { () async throws -> Transcript in
            await previous?.value
            let engine = try await self.prepared(kind: kind, model: model, onStatus: nil)
            return try await engine.transcribe(samples: samples, language: self.requestedLanguage(language))
        }
        lastJob = Task { _ = try? await job.value }
        return try await job.value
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
