import SwiftUI

/// Ask questions about one meeting, or all of them.
struct MeetingAskView: View {
    enum Scope: Equatable {
        case meeting(UUID)
        case all
    }

    @Environment(MeetingPipeline.self) private var pipeline
    @Environment(Preferences.self) private var preferences
    let scope: Scope

    @State private var question = ""
    @State private var turns: [MeetingQuestions.Turn] = []
    @State private var task: Task<Void, Never>?

    private var isAsking: Bool { task != nil }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if turns.isEmpty { intro }
                        ForEach(turns) { turn in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(turn.question)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .textSelection(.enabled)
                                if let answer = turn.answer {
                                    MarkdownView(markdown: answer)
                                } else if let error = turn.error {
                                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                                } else {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text("Thinking…").foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .id(turn.id)
                        }
                    }
                    .padding(20)
                }
                .onChange(of: turns.last?.answer) {
                    if let last = turns.last { withAnimation { proxy.scrollTo(last.id, anchor: .top) } }
                }
            }
            Divider()
            HStack(spacing: 8) {
                TextField(scope == .all ? "Ask about all your meetings…" : "Ask about this meeting…", text: $question, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...4)
                    .onSubmit(ask)
                    .disabled(isAsking)
                if isAsking {
                    Button("Stop") { task?.cancel() }
                } else {
                    Button("Ask", action: ask)
                        .keyboardShortcut(.defaultAction)
                        .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(12)
            Text("Answered by \(preferences.summaryProvider.displayName) (Settings › Summaries). " + privacyNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding([.horizontal, .bottom], 12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDisappear { task?.cancel() }
    }

    private var privacyNote: String {
        switch preferences.summaryProvider.sendsTranscriptOffDevice {
        case false?: "Everything stays on this Mac."
        case true?:  "The relevant transcript text is sent to this service."
        case nil:    "Transcript text goes to the address set there."
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(scope == .all ? "Ask about all your meetings" : "Ask about this meeting").font(.headline)
            Text(scope == .all
                 ? "For example: “What did we decide about the release date?” or “Which meetings talked about the budget?”"
                 : "For example: “What did Anna say about the budget?” or “What are my action items?”")
                .foregroundStyle(.secondary)
        }
    }

    private func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isAsking else { return }
        question = ""
        let earlier = turns
        turns.append(.init(question: text))
        let index = turns.count - 1
        let sources = sources()
        task = Task {
            defer { task = nil }
            do {
                let provider = try preferences.makeSummaryProvider()
                let answer = try await MeetingQuestions(provider: provider).answer(text, about: sources, earlier: earlier)
                turns[index].answer = answer.isEmpty ? "_No answer._" : answer
            } catch is CancellationError {
                turns[index].error = "Stopped."
            } catch {
                turns[index].error = Task.isCancelled ? "Stopped." : error.localizedDescription
            }
        }
    }

    private func sources() -> [MeetingQuestions.Source] {
        let store = pipeline.store
        let meetings: [Meeting]
        switch scope {
        case .meeting(let id): meetings = store.meeting(id: id).map { [$0] } ?? []
        case .all: meetings = store.meetings.filter { $0.status == .transcribed }
        }
        return meetings.map {
            .init(meeting: $0, summary: store.summary(for: $0.id), transcript: store.transcript(for: $0.id))
        }
    }
}
