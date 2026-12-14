import Foundation

/// Who said a segment, when a meeting recorded both sides of a call.
enum Speaker: String, Codable, Hashable {
    /// The person recording (the microphone).
    case me
    /// Everyone else on the call (the Mac's audio output).
    case others

    var label: String {
        switch self {
        case .me:     return "Me"
        case .others: return "Others"
        }
    }
}

/// One stretch of speech with its position in the recording.
struct TranscriptSegment: Codable, Hashable, Identifiable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
    /// Set for meetings that recorded both sides of a call.
    var speaker: Speaker?
    /// Which voice this is (0, 1, …, in order of first speaking), when
    /// speakers were told apart. Within the Others track for two-sided
    /// calls, within the whole recording for in-person meetings.
    var speakerID: Int?

    var id: String { "\(speaker?.rawValue ?? "")\(speakerID.map(String.init) ?? "")\(start)-\(end)" }
}

/// A transcription result: timestamped segments plus the plain text.
struct Transcript: Codable, Hashable {
    var segments: [TranscriptSegment]
    /// The language the engine detected (ISO 639-1), if it reported one.
    var language: String?
    /// Names the user gave speakers, by `speakerKey` ("me", "s0", "s1", …).
    var speakerNames: [String: String]?

    init(segments: [TranscriptSegment], language: String? = nil) {
        self.segments = segments
        self.language = language
    }

    static let empty = Transcript(segments: [])

    /// All segments joined as running text (what dictation pastes).
    var text: String {
        segments.map(\.text).joined(separator: " ")
    }

    var isEmpty: Bool { segments.isEmpty }

    /// Whether segments carry speaker labels.
    var hasSpeakers: Bool { segments.contains { speakerKey($0) != nil } }

    // MARK: Speakers

    /// Stable key for a segment's speaker: "me", "others", or "s<N>" for a
    /// voice told apart by speaker recognition.
    func speakerKey(_ segment: TranscriptSegment) -> String? {
        if let id = segment.speakerID { return "s\(id)" }
        return segment.speaker?.rawValue
    }

    /// Speaker keys in order of first appearance.
    var speakerKeys: [String] {
        var seen = Set<String>()
        return segments.compactMap { speakerKey($0) }.filter { seen.insert($0).inserted }
    }

    /// The label shown for a speaker: the user's name for them, else "Me",
    /// "Others" or "Speaker N".
    func label(forKey key: String) -> String {
        if let name = speakerNames?[key], !name.isEmpty { return name }
        switch key {
        case "me": return Speaker.me.label
        case "others": return Speaker.others.label
        default:
            let number = Int(key.dropFirst()).map { $0 + 1 } ?? 0
            // A two-sided call with one other person: just "Others".
            let voices = Set(segments.compactMap(\.speakerID))
            if voices.count == 1, segments.contains(where: { $0.speakerID != nil && $0.speaker == .others }) {
                return Speaker.others.label
            }
            return "Speaker \(number)"
        }
    }

    func label(for segment: TranscriptSegment) -> String? {
        guard let key = speakerKey(segment) else { return nil }
        // In-person meeting with a single voice: no label needed.
        if segment.speaker == nil, Set(segments.compactMap(\.speakerID)).count < 2, speakerNames?[key] == nil { return nil }
        return label(forKey: key)
    }

    /// One line per segment, prefixed with its timestamp — the form sent to
    /// summary models, so they can cite when things were said.
    var timestampedText: String {
        segments
            .map { "[\(Self.timestamp($0.start))] " + (label(for: $0).map { "\($0): " } ?? "") + $0.text }
            .joined(separator: "\n")
    }

    /// Combine the microphone and system-audio transcripts of one call into
    /// a single conversation labelled Me / Others.
    ///
    /// Without headphones, the microphone also picks up the other people from
    /// the speakers, so their words would appear twice. A microphone segment
    /// is dropped as echo when most of its words were said by Others at the
    /// same time.
    static func merge(me: Transcript, others: Transcript) -> Transcript {
        let othersSegments = others.segments.map { segment -> TranscriptSegment in
            var s = segment
            s.speaker = .others
            return s
        }
        let meSegments = me.segments.compactMap { segment -> TranscriptSegment? in
            let words = Self.words(segment.text)
            guard !words.isEmpty else { return nil }
            // Others' words spoken around the same time (with slack for
            // differing segment boundaries).
            let nearby = othersSegments
                .filter { $0.start <= segment.end + 2 && $0.end >= segment.start - 2 }
                .reduce(into: Set<String>()) { $0.formUnion(Self.words($1.text)) }
            let echoed = words.filter { nearby.contains($0) }.count
            if Double(echoed) / Double(words.count) >= 0.6 { return nil }
            var s = segment
            s.speaker = .me
            return s
        }
        return Transcript(segments: (meSegments + othersSegments).sorted { $0.start < $1.start },
                          language: me.language ?? others.language)
    }

    /// Lower-cased words, ignoring punctuation.
    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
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
