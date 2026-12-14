import Foundation

/// The structure of a meeting summary: which sections to write and what goes
/// in each. Modeled on Meetily's JSON templates.
struct SummaryTemplate: Identifiable, Hashable {
    struct Section: Hashable {
        let title: String
        let instruction: String
    }

    let id: String
    let name: String
    let description: String
    let sections: [Section]

    static func template(id: String?) -> SummaryTemplate {
        builtIn.first { $0.id == id } ?? standard
    }

    static let standard = SummaryTemplate(
        id: "standard",
        name: "Standard meeting",
        description: "Overview, key points, decisions, action items, open questions.",
        sections: [
            .init(title: "Summary", instruction: "3–5 sentences: purpose of the meeting and the main outcome."),
            .init(title: "Key points", instruction: "The important topics discussed, as bullets, with the relevant facts, numbers and timestamps."),
            .init(title: "Decisions", instruction: "Every decision that was made, one bullet each, with the reason if stated."),
            .init(title: "Action items", instruction: "Every task someone agreed to do, as a task list."),
            .init(title: "Open questions", instruction: "Unresolved questions, risks and topics postponed to later."),
        ])

    static let builtIn: [SummaryTemplate] = [
        standard,
        SummaryTemplate(
            id: "standup",
            name: "Daily standup",
            description: "Done, planned, blockers — per person where it's clear.",
            sections: [
                .init(title: "Done", instruction: "What was completed since the last standup, grouped by person when the transcript makes it clear."),
                .init(title: "Planned", instruction: "What people plan to work on next."),
                .init(title: "Blockers", instruction: "Impediments, who is affected, and who will help if stated."),
                .init(title: "Action items", instruction: "Follow-ups agreed during the standup, as a task list."),
            ]),
        SummaryTemplate(
            id: "one-on-one",
            name: "1:1",
            description: "Topics, feedback, agreements and follow-ups.",
            sections: [
                .init(title: "Topics", instruction: "The topics discussed, each with a short summary."),
                .init(title: "Feedback", instruction: "Feedback given in either direction, factual and neutral."),
                .init(title: "Agreements", instruction: "What was agreed, including goals or expectations."),
                .init(title: "Action items", instruction: "Follow-ups, as a task list."),
            ]),
        SummaryTemplate(
            id: "client-call",
            name: "Client / sales call",
            description: "Needs, objections, commitments and next steps.",
            sections: [
                .init(title: "Summary", instruction: "Who the client is (if stated), why they met, and the overall outcome."),
                .init(title: "Needs and pain points", instruction: "Requirements, problems and goals the client described."),
                .init(title: "Concerns and objections", instruction: "Doubts, objections or risks the client raised, and how they were answered."),
                .init(title: "Commitments", instruction: "What each side promised: offers, prices, timelines, deliverables."),
                .init(title: "Next steps", instruction: "Agreed next steps, as a task list."),
            ]),
        SummaryTemplate(
            id: "retrospective",
            name: "Retrospective",
            description: "What went well, what didn't, improvements.",
            sections: [
                .init(title: "What went well", instruction: "Positive points raised."),
                .init(title: "What didn't go well", instruction: "Problems and frustrations raised."),
                .init(title: "Improvements", instruction: "Ideas and agreed changes for the next iteration."),
                .init(title: "Action items", instruction: "Concrete follow-ups, as a task list."),
            ]),
    ]
}
