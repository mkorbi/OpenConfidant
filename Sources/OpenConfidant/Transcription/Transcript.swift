import Foundation

/// One stretch of speech with its position in the recording.
struct TranscriptSegment: Codable, Hashable, Identifiable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String

    var id: String { "\(start)-\(end)" }
}

/// A transcription result: timestamped segments plus the plain text.
struct Transcript: Codable, Hashable {
    var segments: [TranscriptSegment]

    static let empty = Transcript(segments: [])

    /// All segments joined as running text (what dictation pastes).
    var text: String {
        segments.map(\.text).joined(separator: " ")
    }

    var isEmpty: Bool { segments.isEmpty }

    /// One line per segment, prefixed with its timestamp — the form sent to
    /// summary models, so they can cite when things were said.
    var timestampedText: String {
        segments
            .map { "[\(Self.timestamp($0.start))] \($0.text)" }
            .joined(separator: "\n")
    }

    /// "m:ss", or "h:mm:ss" past an hour.
    static func timestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }
}
