import AppKit
import Observation

/// The meeting library: one folder per meeting under Application Support.
/// Plain files keep everything inspectable in Finder and need no migrations.
@MainActor
@Observable
final class MeetingStore {
    private(set) var meetings: [Meeting] = []
    /// Search text per meeting, loaded from disk on first search.
    @ObservationIgnored private var searchCache: [UUID: MeetingSearch.Document] = [:]

    static var directory: URL {
        let url = RecordingStore.baseDirectory.appendingPathComponent("Meetings", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    init() {
        reload()
    }

    // MARK: Paths

    func folder(for id: UUID) -> URL {
        Self.directory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// Your microphone.
    func audioURL(for id: UUID) -> URL { folder(for: id).appendingPathComponent("audio.wav") }
    /// The other side of the call (system audio), if it was recorded.
    func systemAudioURL(for id: UUID) -> URL { folder(for: id).appendingPathComponent("system.wav") }
    private func metadataURL(for id: UUID) -> URL { folder(for: id).appendingPathComponent("meeting.json") }
    private func transcriptURL(for id: UUID) -> URL { folder(for: id).appendingPathComponent("transcript.json") }
    private func summaryURL(for id: UUID) -> URL { folder(for: id).appendingPathComponent("summary.md") }

    func meeting(id: UUID) -> Meeting? { meetings.first { $0.id == id } }

    // MARK: Lifecycle

    /// Create the folder and metadata for a meeting that's about to record.
    func create(startedAt: Date) throws -> Meeting {
        let meeting = Meeting(startedAt: startedAt)
        try FileManager.default.createDirectory(at: folder(for: meeting.id), withIntermediateDirectories: true)
        try write(meeting)
        meetings.insert(meeting, at: 0)
        return meeting
    }

    /// Persist changes to a meeting's metadata.
    func update(_ id: UUID, _ change: (inout Meeting) -> Void) {
        guard let index = meetings.firstIndex(where: { $0.id == id }) else { return }
        change(&meetings[index])
        try? write(meetings[index])
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update(id) {
            $0.title = trimmed
            $0.titleIsCustom = true
        }
    }

    /// Move a meeting's folder to the Trash (recoverable).
    func delete(_ id: UUID) {
        NSWorkspace.shared.recycle([folder(for: id)]) { _, _ in }
        meetings.removeAll { $0.id == id }
        searchCache[id] = nil
    }

    func reveal(_ id: UUID) {
        NSWorkspace.shared.activateFileViewerSelecting([folder(for: id)])
    }

    // MARK: Transcript & summary

    func transcript(for id: UUID) -> Transcript? {
        guard let data = try? Data(contentsOf: transcriptURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(Transcript.self, from: data)
    }

    func saveTranscript(_ transcript: Transcript, for id: UUID) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        try encoder.encode(transcript).write(to: transcriptURL(for: id), options: .atomic)
        searchCache[id] = nil
    }

    func summary(for id: UUID) -> String? {
        try? String(contentsOf: summaryURL(for: id), encoding: .utf8)
    }

    func saveSummary(_ markdown: String, for id: UUID) throws {
        try markdown.write(to: summaryURL(for: id), atomically: true, encoding: .utf8)
        searchCache[id] = nil
    }

    // MARK: Audio retention

    /// Delete the recordings of transcribed meetings that started more than
    /// `days` days ago. Transcripts and summaries are kept. Returns the
    /// number of meetings whose audio was deleted.
    @discardableResult
    func deleteAudio(olderThanDays days: Int, now: Date = Date()) -> Int {
        guard days > 0 else { return 0 }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        var count = 0
        for meeting in meetings where meeting.status == .transcribed && meeting.audioDeletedAt == nil && meeting.startedAt < cutoff {
            for url in [audioURL(for: meeting.id), systemAudioURL(for: meeting.id)] {
                try? FileManager.default.removeItem(at: url)
            }
            update(meeting.id) { $0.audioDeletedAt = now }
            count += 1
        }
        return count
    }

    // MARK: Search

    func search(_ query: String) -> [MeetingSearch.Hit] {
        MeetingSearch.search(query, in: meetings) { meeting in
            if let cached = searchCache[meeting.id] { return cached }
            let doc = MeetingSearch.Document(
                summary: summary(for: meeting.id) ?? "",
                segments: transcript(for: meeting.id)?.segments ?? [])
            searchCache[meeting.id] = doc
            return doc
        }
    }

    // MARK: Loading

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        meetings = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("meeting.json")) else { return nil }
            return try? Self.decoder.decode(Meeting.self, from: data)
        }
        .sorted { $0.startedAt > $1.startedAt }
    }

    /// Meetings the app quit or crashed during: repair their audio so they
    /// can be transcribed, and flag them. Call once at launch.
    func recoverInterrupted() -> [UUID] {
        var recovered: [UUID] = []
        for meeting in meetings where meeting.status == .recording || meeting.status == .transcribing {
            let url = audioURL(for: meeting.id)
            if meeting.status == .recording {
                guard let duration = try? WAVWriter.repairHeader(at: url, sampleRate: Int(AudioRecorder.sampleRate)),
                      duration >= 0.5 else {
                    update(meeting.id) {
                        $0.status = .failed
                        $0.errorMessage = "The recording was interrupted before any audio was saved."
                    }
                    continue
                }
                var total = duration
                let system = systemAudioURL(for: meeting.id)
                if FileManager.default.fileExists(atPath: system.path),
                   let systemDuration = try? WAVWriter.repairHeader(at: system, sampleRate: Int(AudioRecorder.sampleRate)) {
                    total = max(total, systemDuration)
                }
                update(meeting.id) { $0.duration = total }
            }
            update(meeting.id) { $0.status = .needsTranscription }
            recovered.append(meeting.id)
        }
        return recovered
    }

    private func write(_ meeting: Meeting) throws {
        try Self.encoder.encode(meeting).write(to: metadataURL(for: meeting.id), options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
