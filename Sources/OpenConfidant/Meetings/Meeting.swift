import Foundation

/// A recorded meeting. Stored as a folder in
/// `~/Library/Application Support/OpenConfidant/Meetings/<id>/`:
///
///     meeting.json     this metadata
///     audio.wav        the recording (16 kHz mono)
///     transcript.json  timestamped segments
///     summary.md       the latest summary (Markdown)
struct Meeting: Codable, Identifiable, Hashable {
    enum Status: String, Codable {
        /// Audio is being captured (or the app quit/crashed while it was).
        case recording
        /// Audio is saved; transcription hasn't finished yet.
        case needsTranscription
        case transcribing
        case transcribed
        case failed
    }

    let id: UUID
    var title: String
    /// True once the user renamed it; generated titles never overwrite theirs.
    var titleIsCustom: Bool
    let startedAt: Date
    var duration: TimeInterval
    var status: Status
    var errorMessage: String?
    var summaryTemplateID: String?
    /// e.g. "Claude · claude-opus-5-5" — who wrote the current summary.
    var summaryGeneratedBy: String?
    var summaryGeneratedAt: Date?

    init(startedAt: Date) {
        id = UUID()
        self.startedAt = startedAt
        title = "Meeting " + startedAt.formatted(date: .abbreviated, time: .shortened)
        titleIsCustom = false
        duration = 0
        status = .recording
    }
}
