import Foundation

/// A recorded meeting. Stored as a folder in
/// `~/Library/Application Support/OpenConfidant/Meetings/<id>/`:
///
///     meeting.json     this metadata
///     audio.wav        your microphone (16 kHz mono)
///     system.wav       what the Mac played: the other people on a call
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
    /// Whether the other side of the call was recorded to `system.wav`
    /// (nil for meetings recorded before system audio existed).
    var hasSystemAudio: Bool?
    var status: Status
    var errorMessage: String?
    var summaryTemplateID: String?
    /// e.g. "Claude · claude-opus-5-5" — who wrote the current summary.
    var summaryGeneratedBy: String?
    var summaryGeneratedAt: Date?
    /// People invited, from the calendar event the meeting belongs to.
    var attendees: [String]?
    /// Action items already added to Reminders (so they aren't added twice).
    var remindersAdded: [String]?
    /// When the audio files were deleted to save space (transcript and summary stay).
    var audioDeletedAt: Date?

    init(startedAt: Date) {
        id = UUID()
        self.startedAt = startedAt
        title = "Meeting " + startedAt.formatted(date: .abbreviated, time: .shortened)
        titleIsCustom = false
        duration = 0
        status = .recording
    }
}
