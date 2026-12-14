import Foundation

/// Full-text search over meeting titles, summaries and transcripts.
/// Every word of the query must appear somewhere in the meeting; case and
/// accents are ignored ("muller" finds "Müller").
struct MeetingSearch {
    struct Hit {
        let meeting: Meeting
        /// Where the first word matched, for the list: "[12:30] …text…".
        let snippet: String?
    }

    /// What's searched for one meeting.
    struct Document {
        var summary: String
        var transcript: Transcript
        var segments: [TranscriptSegment] { transcript.segments }

        init(summary: String, transcript: Transcript) {
            self.summary = summary
            self.transcript = transcript
        }

        init(summary: String, segments: [TranscriptSegment]) {
            self.init(summary: summary, transcript: Transcript(segments: segments))
        }
    }

    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    static func words(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func search(_ query: String, in meetings: [Meeting], document: (Meeting) -> Document) -> [Hit] {
        let words = words(in: query)
        guard !words.isEmpty else { return meetings.map { Hit(meeting: $0, snippet: nil) } }
        return meetings.compactMap { meeting in
            let doc = document(meeting)
            let haystacks = [meeting.title, doc.summary] + (meeting.attendees ?? [])
                + Array((doc.transcript.speakerNames ?? [:]).values) + doc.segments.map(\.text)
            let allFound = words.allSatisfy { word in
                haystacks.contains { $0.range(of: word, options: options) != nil }
            }
            guard allFound else { return nil }
            return Hit(meeting: meeting, snippet: snippet(for: words, title: meeting.title, attendees: meeting.attendees ?? [], doc: doc))
        }
    }

    /// The first transcript line containing a query word (with its time),
    /// else the summary passage around it, else the matching invitee.
    /// None when the title matched.
    static func snippet(for words: [String], title: String, attendees: [String] = [], doc: Document) -> String? {
        if words.allSatisfy({ title.range(of: $0, options: options) != nil }) { return nil }
        for word in words {
            if let segment = doc.segments.first(where: { $0.text.range(of: word, options: options) != nil }) {
                let speaker = doc.transcript.label(for: segment).map { $0 + ": " } ?? ""
                return "[\(Transcript.timestamp(segment.start))] \(speaker)" + excerpt(segment.text, around: word)
            }
        }
        for word in words where doc.summary.range(of: word, options: options) != nil {
            return excerpt(MarkdownBlock.plainText(doc.summary.replacingOccurrences(of: "\n", with: " ")), around: word)
        }
        let invited = attendees.filter { name in words.contains { name.range(of: $0, options: options) != nil } }
        return invited.isEmpty ? nil : "Invited: " + invited.joined(separator: ", ")
    }

    /// About 80 characters of `text` around the first occurrence of `word`.
    static func excerpt(_ text: String, around word: String, radius: Int = 40) -> String {
        guard let range = text.range(of: word, options: options) else { return String(text.prefix(radius * 2)) }
        let start = text.index(range.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        var result = text[start..<end].trimmingCharacters(in: .whitespaces)
        if start > text.startIndex { result = "…" + result }
        if end < text.endIndex { result += "…" }
        return result
    }
}
