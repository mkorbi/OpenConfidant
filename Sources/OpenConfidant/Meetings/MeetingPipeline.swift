import Foundation
import Observation

/// Runs the work that follows a meeting recording: transcription, then the
/// summary. Tracks what's in progress per meeting for the UI.
@MainActor
@Observable
final class MeetingPipeline {
    enum Activity: Equatable {
        case transcribing(progress: Double?)
        case summarizing(step: String)
    }

    let store: MeetingStore
    private let transcription: TranscriptionService
    private let preferences: Preferences
    private let keepAwake = KeepAwake(reason: "Transcribing and summarising a meeting")

    /// In-progress work, by meeting.
    private(set) var activity: [UUID: Activity] = [:]
    /// The last summary error, by meeting (cleared on the next attempt).
    private(set) var summaryErrors: [UUID: String] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]

    init(store: MeetingStore, transcription: TranscriptionService, preferences: Preferences) {
        self.store = store
        self.transcription = transcription
        self.preferences = preferences
    }

    func isBusy(_ id: UUID) -> Bool { activity[id] != nil }

    // MARK: Transcription

    func transcribe(_ id: UUID) {
        guard activity[id] == nil, store.meeting(id: id) != nil else { return }
        activity[id] = .transcribing(progress: nil)
        store.update(id) {
            $0.status = .transcribing
            $0.errorMessage = nil
        }
        keepAwake.begin()
        tasks[id] = Task {
            defer { finish(id) }
            do {
                let systemURL = store.systemAudioURL(for: id)
                let twoSided = store.meeting(id: id)?.hasSystemAudio == true
                    && FileManager.default.fileExists(atPath: systemURL.path)
                // With both sides, each track is half of the progress bar.
                let share = twoSided ? 0.5 : 1.0
                var transcript = try await transcription.transcribeFile(
                    url: store.audioURL(for: id),
                    engine: preferences.engine,
                    model: preferences.activeModelIdentifier,
                    language: preferences.language,
                    onProgress: { fraction in self.activity[id] = .transcribing(progress: fraction * share) })
                if twoSided {
                    let others = try await transcription.transcribeFile(
                        url: systemURL,
                        engine: preferences.engine,
                        model: preferences.activeModelIdentifier,
                        language: preferences.language,
                        onProgress: { fraction in self.activity[id] = .transcribing(progress: 0.5 + fraction * 0.5) })
                    transcript = Transcript.merge(me: transcript, others: others)
                }
                try store.saveTranscript(transcript, for: id)
                store.update(id) { $0.status = .transcribed }
                if preferences.autoSummarize, !transcript.isEmpty {
                    activity[id] = nil
                    // A failed summary keeps the transcript; the error shows in the window.
                    _ = try? await runSummary(id, templateID: preferences.summaryTemplateID)
                }
            } catch is CancellationError {
                store.update(id) { $0.status = .needsTranscription }
            } catch {
                if store.meeting(id: id)?.status == .transcribing {
                    store.update(id) {
                        $0.status = .failed
                        $0.errorMessage = "Transcription failed: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    // MARK: Summary

    func summarize(_ id: UUID, templateID: String) {
        guard activity[id] == nil, store.meeting(id: id)?.status == .transcribed else { return }
        keepAwake.begin()
        tasks[id] = Task {
            defer { finish(id) }
            try? await runSummary(id, templateID: templateID)
        }
    }

    func cancel(_ id: UUID) {
        tasks[id]?.cancel()
    }

    /// Errors are recorded in `summaryErrors`; rethrown only for the caller's flow.
    private func runSummary(_ id: UUID, templateID: String) async throws {
        guard let meeting = store.meeting(id: id), let transcript = store.transcript(for: id) else { return }
        summaryErrors[id] = nil
        activity[id] = .summarizing(step: "Preparing…")
        do {
            let provider = try preferences.makeSummaryProvider()
            let service = SummaryService(provider: provider, language: preferences.summaryLanguage)
            let summary = try await service.summarize(
                transcript,
                template: SummaryTemplate.template(id: templateID),
                startedAt: meeting.startedAt,
                duration: meeting.duration,
                progress: { [weak self] step in
                    Task { @MainActor in
                        if self?.activity[id] != nil { self?.activity[id] = .summarizing(step: step) }
                    }
                })
            try store.saveSummary(summary.markdown, for: id)
            store.update(id) {
                $0.summaryTemplateID = templateID
                $0.summaryGeneratedBy = provider.label
                $0.summaryGeneratedAt = Date()
                if let title = summary.title, !$0.titleIsCustom { $0.title = title }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            summaryErrors[id] = error.localizedDescription
            throw error
        }
    }

    private func finish(_ id: UUID) {
        activity[id] = nil
        tasks[id] = nil
        keepAwake.end()
    }
}
