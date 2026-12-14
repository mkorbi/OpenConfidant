import Foundation

/// Answers questions about one meeting or all of them, using the summary
/// provider chosen in Settings. Only the material that fits the model is
/// sent: whole transcripts when they fit, otherwise the summaries plus the
/// transcript passages that match the question best.
struct MeetingQuestions {
    struct Source {
        let meeting: Meeting
        let summary: String?
        let transcript: Transcript?
    }

    struct Turn: Identifiable {
        let id = UUID()
        let question: String
        var answer: String?
        var error: String?
    }

    let provider: SummaryProvider

    func answer(_ question: String, about sources: [Source], earlier: [Turn]) async throws -> String {
        let history = earlier.suffix(3).compactMap { turn -> String? in
            guard let answer = turn.answer else { return nil }
            return "Q: \(turn.question)\nA: \(String(answer.prefix(1500)))"
        }.joined(separator: "\n\n")
        let budget = provider.maxInputCharacters - 2_500 - history.count - question.count
        let material = Self.context(for: question, sources: sources, budget: max(1_000, budget))
        var prompt = "<meetings>\n\(material)\n</meetings>\n\n"
        if !history.isEmpty { prompt += "Earlier in this conversation:\n\(history)\n\n" }
        prompt += "Question: \(question)"
        let output = try await provider.complete(system: Self.system, prompt: prompt)
        return stripReasoning(output).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let system = """
        You answer questions about the user's recorded meetings, using only the meeting material provided \
        (calendar details, summaries and transcript excerpts). Transcript lines start with the speaker: "Me" \
        (or the user's own name) is the user, "Others" everyone else on the call, and "Speaker 2" etc. or \
        a name are individual voices told apart automatically.
        - Answer concisely, in the language of the question. Markdown is fine.
        - Say where the answer comes from: the meeting title and the time of the transcript line itself, \
        shown at the start of the line in [brackets], e.g. (Release planning, 12:30).
        - If the material doesn't answer the question, say so plainly. Don't guess or add outside knowledge.
        - Transcripts come from speech recognition and can misspell names and terms.
        """

    // MARK: Choosing what to send

    static func context(for question: String, sources: [Source], budget: Int) -> String {
        let keywords = keywords(in: question)

        // One meeting that fits whole: send everything.
        if sources.count == 1, let only = sources.first {
            let whole = header(only) + summaryBlock(only.summary, limit: .max)
                + "Transcript:\n" + (only.transcript?.timestampedText ?? "(none)")
            if whole.count <= budget { return whole }
        }

        // Otherwise: an overview (headers and summaries, newest first) in up
        // to half the budget, then the best-matching transcript passages.
        var text = ""
        let overviewBudget = sources.count == 1 ? budget / 3 : budget / 2
        let perSummary = max(600, overviewBudget / max(1, sources.count))
        for source in sources.sorted(by: { $0.meeting.startedAt > $1.meeting.startedAt }) {
            let block = header(source) + summaryBlock(source.summary, limit: perSummary)
            if text.count + block.count > overviewBudget { break }
            text += block + "\n"
        }

        var passages: [(score: Int, source: Source, segments: [TranscriptSegment])] = []
        for source in sources {
            for part in SummaryService.split(source.transcript?.segments ?? [], maxCharacters: 1_500) {
                let score = Self.score(Transcript(segments: part).text, keywords: keywords)
                if score > 0 { passages.append((score, source, part)) }
            }
        }
        var remaining = budget - text.count
        var chosen: [(source: Source, segments: [TranscriptSegment])] = []
        for passage in passages.sorted(by: { $0.score > $1.score }) {
            let size = passage.segments.reduce(0) { $0 + $1.text.count + 20 } + 80
            guard size <= remaining else { continue }
            chosen.append((passage.source, passage.segments))
            remaining -= size
        }
        // In reading order: by meeting date, then time in the meeting.
        chosen.sort {
            $0.source.meeting.startedAt != $1.source.meeting.startedAt
                ? $0.source.meeting.startedAt < $1.source.meeting.startedAt
                : ($0.segments.first?.start ?? 0) < ($1.segments.first?.start ?? 0)
        }
        for (source, segments) in chosen {
            let range = "\(Transcript.timestamp(segments.first?.start ?? 0))–\(Transcript.timestamp(segments.last?.end ?? 0))"
            text += "#### Transcript excerpt — \(source.meeting.title) (\(range))\n"
                + Transcript(segments: segments).timestampedText + "\n\n"
        }
        return text
    }

    private static func header(_ source: Source) -> String {
        let m = source.meeting
        var line = "### \(m.title)\n\(m.startedAt.formatted(date: .complete, time: .shortened)), \(Transcript.timestamp(m.duration)) long"
        if let attendees = m.attendees, !attendees.isEmpty { line += "; invited: " + attendees.joined(separator: ", ") }
        return line + "\n"
    }

    private static func summaryBlock(_ summary: String?, limit: Int) -> String {
        guard let summary, !summary.isEmpty else { return "(no summary)\n" }
        let text = summary.count > limit ? String(summary.prefix(limit)) + "…" : summary
        return "Summary:\n\(text)\n"
    }

    private static let stopwords: Set<String> = [
        "what", "when", "where", "which", "who", "whom", "why", "how", "about", "does", "did", "have", "has",
        "with", "that", "this", "there", "from", "were", "was", "they", "them", "their", "into", "said", "say",
        "tell", "meeting", "meetings", "the", "and", "for", "any", "all", "our", "you", "your",
        "wann", "wer", "wie", "welche", "welcher", "über", "haben", "hat", "wurde", "wurden", "sind", "gesagt",
        "der", "die", "das", "und", "mit", "von", "ein", "eine", "einem", "einen", "wir", "ich", "gab", "gibt",
    ]

    static func keywords(in question: String) -> [String] {
        question.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && ($0.count >= 3 || $0.allSatisfy(\.isNumber)) && !stopwords.contains($0) }
    }

    static func score(_ text: String, keywords: [String]) -> Int {
        keywords.reduce(0) { total, word in
            var count = 0
            var range = text.startIndex..<text.endIndex
            while let found = text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: range) {
                count += 1
                range = found.upperBound..<text.endIndex
            }
            return total + count
        }
    }
}
