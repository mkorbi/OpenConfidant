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

    // MARK: Live transcription

    /// Transcripts of meetings being recorded right now, growing chunk by chunk.
    private(set) var liveTranscripts: [UUID: Transcript] = [:]
    private var live: [UUID: LiveMeetingTranscriber] = [:]

    /// Start transcribing a meeting while it records. Call once the
    /// recorders are running.
    func startLive(_ id: UUID) {
        guard let meeting = store.meeting(id: id) else { return }
        var tracks: [(url: URL, speaker: Speaker?)] = [(store.audioURL(for: id), meeting.hasSystemAudio == true ? .me : nil)]
        if meeting.hasSystemAudio == true { tracks.append((store.systemAudioURL(for: id), .others)) }
        let transcription = transcription
        let engine = preferences.engine, model = preferences.activeModelIdentifier
        let transcriber = LiveMeetingTranscriber(tracks: tracks, language: preferences.language) { samples, language in
            try await transcription.transcribeSamples(samples, engine: engine, model: model, language: language)
        }
        transcriber.onUpdate = { [weak self] transcript in self?.liveTranscripts[id] = transcript }
        live[id] = transcriber
        liveTranscripts[id] = .empty
        transcriber.start()
    }

    /// The meeting's recording stopped: finish its transcript (with live
    /// transcription, only the last chunk is left), then summarise.
    func finishRecording(_ id: UUID) {
        guard let transcriber = live.removeValue(forKey: id) else {
            transcribe(id)
            return
        }
        run(id, summarize: preferences.autoSummarize) { [weak self] in
            do {
                return try await transcriber.finish()
            } catch {
                // Fall back to transcribing the whole recording.
                guard let self else { throw error }
                return try await self.wholeRecordingTranscript(id)
            }
        }
    }

    /// Stop live transcription of a meeting that was discarded.
    func discardLive(_ id: UUID) {
        live.removeValue(forKey: id)?.cancel()
        liveTranscripts[id] = nil
    }

    // MARK: Transcription

    /// Transcribe the whole recording (recovered meetings, or re-transcribing
    /// with a different model). `summarize` runs the summary afterwards when
    /// auto-summarise is on.
    func transcribe(_ id: UUID, summarize: Bool = true) {
        run(id, summarize: summarize && preferences.autoSummarize) { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.wholeRecordingTranscript(id)
        }
    }

    private func run(_ id: UUID, summarize: Bool, produce: @escaping () async throws -> Transcript) {
        guard activity[id] == nil, store.meeting(id: id) != nil else { return }
        activity[id] = .transcribing(progress: nil)
        store.update(id) {
            $0.status = .transcribing
            $0.errorMessage = nil
        }
        keepAwake.begin()
        tasks[id] = Task {
            defer {
                liveTranscripts[id] = nil
                finish(id)
            }
            do {
                let transcript = try await produce()
                try store.saveTranscript(transcript, for: id)
                store.update(id) { $0.status = .transcribed }
                if summarize, !transcript.isEmpty {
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

    /// Transcribe the meeting's audio files from start to end.
    private func wholeRecordingTranscript(_ id: UUID) async throws -> Transcript {
        let systemURL = store.systemAudioURL(for: id)
        let twoSided = store.meeting(id: id)?.hasSystemAudio == true
            && FileManager.default.fileExists(atPath: systemURL.path)
        // With both sides, each track is half of the progress bar.
        let share = twoSided ? 0.5 : 1.0
        let me = try await transcription.transcribeFile(
            url: store.audioURL(for: id),
            engine: preferences.engine,
            model: preferences.activeModelIdentifier,
            language: preferences.language,
            onProgress: { fraction in self.activity[id] = .transcribing(progress: fraction * share) })
        guard twoSided else { return me }
        let others = try await transcription.transcribeFile(
            url: systemURL,
            engine: preferences.engine,
            model: preferences.activeModelIdentifier,
            language: preferences.language,
            onProgress: { fraction in self.activity[id] = .transcribing(progress: 0.5 + fraction * 0.5) })
        return Transcript.merge(me: me, others: others)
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
                attendees: meeting.attendees ?? [],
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
