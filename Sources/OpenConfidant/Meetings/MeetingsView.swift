import SwiftUI
import UniformTypeIdentifiers

/// The meeting library: a list of meetings, each with its summary,
/// timestamped transcript, and recording.
struct MeetingsView: View {
    @Environment(MeetingPipeline.self) private var pipeline
    @Environment(RecordingController.self) private var controller
    @Environment(AppState.self) private var appState
    @State private var selection: UUID?
    @State private var query = ""
    @State private var askingAll = false

    private var store: MeetingStore { pipeline.store }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(store.search(query), id: \.meeting.id) { hit in
                    let meeting = hit.meeting
                    MeetingRow(meeting: meeting, activity: pipeline.activity[meeting.id], snippet: hit.snippet)
                        .tag(meeting.id)
                        .contextMenu {
                            Button("Show in Finder") { store.reveal(meeting.id) }
                            Divider()
                            Button("Move to Trash", role: .destructive) { delete(meeting.id) }
                                .disabled(controller.activeMeetingID == meeting.id)
                        }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            .searchable(text: $query, placement: .sidebar, prompt: "Search meetings")
            .overlay {
                if !query.isEmpty, store.search(query).isEmpty {
                    ContentUnavailableView.search(text: query)
                } else if store.meetings.isEmpty {
                    ContentUnavailableView(
                        "No meetings yet",
                        systemImage: "person.2.wave.2",
                        description: Text("Start a meeting from the menu bar. It's recorded, transcribed and summarised on this Mac."))
                }
            }
            .toolbar {
                ToolbarItem {
                    Button { askingAll = true } label: { Label("Ask All Meetings", systemImage: "bubble.left.and.text.bubble.right") }
                        .help("Ask a question across all your meetings")
                        .disabled(!store.meetings.contains { $0.status == .transcribed })
                }
                ToolbarItem {
                    if appState.recordingIsMeeting {
                        Button { controller.stop() } label: { Label("Stop Meeting", systemImage: "stop.circle.fill") }
                            .tint(.red)
                    } else {
                        Button { controller.startMeeting() } label: { Label("Start Meeting", systemImage: "record.circle") }
                            .disabled(appState.isRecording)
                    }
                }
            }
        } detail: {
            if let id = selection, let meeting = store.meeting(id: id) {
                MeetingDetailView(meeting: meeting)
                    .id(id)
            } else {
                Text("Select a meeting").foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .sheet(isPresented: $askingAll) {
            VStack(spacing: 0) {
                HStack {
                    Text("Ask All Meetings").font(.headline)
                    Spacer()
                    Button("Done") { askingAll = false }.keyboardShortcut(.cancelAction)
                }
                .padding(12)
                Divider()
                MeetingAskView(scope: .all)
            }
            .frame(width: 640, height: 560)
        }
        .onAppear {
            store.reload()
            if selection == nil { selection = store.meetings.first?.id }
        }
        .onChange(of: store.meetings.first?.id) { _, newest in
            // Jump to a meeting that was just started.
            if let newest, controller.activeMeetingID == newest { selection = newest }
        }
    }

    private func delete(_ id: UUID) {
        pipeline.cancel(id)
        if selection == id { selection = nil }
        store.delete(id)
    }
}

private struct MeetingRow: View {
    let meeting: Meeting
    let activity: MeetingPipeline.Activity?
    var snippet: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meeting.title).lineLimit(1)
            if let snippet {
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(meeting.startedAt.formatted(date: .abbreviated, time: .shortened))
                if meeting.duration > 0 { Text("· " + Transcript.timestamp(meeting.duration)) }
                Spacer(minLength: 0)
                status
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var status: some View {
        if activity != nil {
            ProgressView().controlSize(.mini)
        } else {
            switch meeting.status {
            case .recording:          Image(systemName: "record.circle").foregroundStyle(.red)
            case .failed:             Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
            case .needsTranscription: Image(systemName: "clock")
            default:                  EmptyView()
            }
        }
    }
}

// MARK: - Detail

private struct MeetingDetailView: View {
    @Environment(MeetingPipeline.self) private var pipeline
    @Environment(Preferences.self) private var preferences
    let meeting: Meeting

    private enum Tab: String, CaseIterable { case summary = "Summary", transcript = "Transcript", ask = "Ask" }

    @State private var tab: Tab = .summary
    @State private var title = ""
    @State private var player = MeetingAudioPlayer()
    @State private var transcript: Transcript?
    @State private var summary: String?
    @State private var templateID = SummaryTemplate.standard.id
    @State private var showingReminders = false

    private var store: MeetingStore { pipeline.store }
    private var activity: MeetingPipeline.Activity? { pipeline.activity[meeting.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding([.horizontal, .top], 20)
                .padding(.bottom, 12)
            Divider()
            content
        }
        .onAppear {
            title = meeting.title
            templateID = meeting.summaryTemplateID ?? preferences.summaryTemplateID
            loadFiles()
        }
        .onChange(of: meeting.title) { title = meeting.title }
        .onChange(of: meeting.status) { loadFiles() }
        .onChange(of: activity) { loadFiles() }
        .onDisappear { player.stop() }
    }

    private func loadFiles() {
        transcript = store.transcript(for: meeting.id)
        summary = store.summary(for: meeting.id)
        if meeting.status != .recording {
            player.load([store.audioURL(for: meeting.id), store.systemAudioURL(for: meeting.id)])
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Title", text: $title)
                .textFieldStyle(.plain)
                .font(.title2.bold())
                .onSubmit { store.rename(meeting.id, to: title) }
            HStack(spacing: 12) {
                Label(meeting.startedAt.formatted(date: .complete, time: .shortened), systemImage: "calendar")
                if meeting.duration > 0 {
                    Label(Transcript.timestamp(meeting.duration), systemImage: "clock")
                }
                Spacer()
                if let attendees = meeting.attendees, !attendees.isEmpty {
                    Label(attendees.count == 1 ? attendees[0] : "\(attendees.count) people", systemImage: "person.crop.circle")
                        .help("Invited: " + attendees.joined(separator: ", "))
                }
                if meeting.audioDeletedAt != nil {
                    Label("Audio deleted", systemImage: "waveform.slash")
                        .help("The recording was deleted to save space (Settings › General › Meetings). Transcript and summary are kept.")
                } else if meeting.hasSystemAudio == true {
                    Label("Both sides", systemImage: "person.2")
                        .help("Your microphone and the other side of the call were recorded.")
                }
                if meeting.status != .recording, player.isLoaded {
                    Button { player.togglePlay() } label: {
                        Label(player.isPlaying ? "Pause" : "Play",
                              systemImage: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                    if player.currentTime > 0 {
                        Text(Transcript.timestamp(player.currentTime)).monospacedDigit()
                    }
                }
                Button { store.reveal(meeting.id) } label: { Image(systemName: "folder") }
                    .help("Show in Finder")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)

            Picker("", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)
            .padding(.top, 4)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch (meeting.status, activity) {
        case (.recording, _):
            VStack(spacing: 0) {
                if preferences.remindConsentAtMeetingStart {
                    Label("Let everyone know you're recording, and make sure they agree.", systemImage: "hand.raised")
                        .padding(10)
                        .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                        .padding(.top, 16)
                }
                if let live = pipeline.liveTranscripts[meeting.id], !live.isEmpty {
                    segmentList(live, live: true)
                } else {
                    placeholder("Recording…", systemImage: "record.circle",
                                detail: "The transcript appears here as the meeting goes on, about every 20 seconds of speech.")
                }
            }
        case (_, .identifyingSpeakers?):
            VStack(spacing: 12) {
                ProgressView()
                Text("Telling speakers apart…").foregroundStyle(.secondary)
                Text("The first time, the speaker model is downloaded.").font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case (_, .transcribing(let progress)?):
            VStack(spacing: 12) {
                if let progress, progress > 0 { ProgressView(value: progress).frame(width: 240) } else { ProgressView() }
                Text(progress == nil ? "Finishing the transcript…" : "Transcribing…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case (.needsTranscription, nil), (.failed, nil):
            VStack(spacing: 12) {
                if let error = meeting.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                Button("Transcribe") { pipeline.transcribe(meeting.id) }
                    .buttonStyle(.borderedProminent)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            switch tab {
            case .summary:    summaryPane
            case .transcript: transcriptPane
            case .ask:        MeetingAskView(scope: .meeting(meeting.id))
            }
        }
    }

    // MARK: Summary

    private var summaryPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Picker("Template", selection: $templateID) {
                    ForEach(SummaryTemplate.builtIn) { Text($0.name).tag($0.id) }
                }
                .frame(maxWidth: 260)
                if case .summarizing(let step)? = activity {
                    ProgressView().controlSize(.small)
                    Text(step).foregroundStyle(.secondary).lineLimit(1)
                    Button("Cancel") { pipeline.cancel(meeting.id) }
                } else {
                    Button(summary == nil ? "Summarise" : "Regenerate") {
                        pipeline.summarize(meeting.id, templateID: templateID)
                    }
                    .disabled(transcript?.isEmpty ?? true)
                }
                Spacer()
                if let summary {
                    Button { copy(MeetingExporter.markdown(meeting: meeting, summary: summary, transcript: nil)) } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .help("Copy as Markdown")
                    let tasks = MarkdownBlock.openTasks(in: summary)
                    if !tasks.isEmpty {
                        Button { showingReminders = true } label: { Image(systemName: "checklist") }
                            .help("Add action items to Reminders")
                            .sheet(isPresented: $showingReminders) {
                                SendToRemindersView(meeting: meeting, items: tasks)
                            }
                    }
                    exportMenu
                }
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            if let error = pipeline.summaryErrors[meeting.id] {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
            Divider()

            ScrollView {
                if let summary {
                    VStack(alignment: .leading, spacing: 12) {
                        MarkdownView(markdown: summary)
                        if let by = meeting.summaryGeneratedBy {
                            Text("Written by \(by)" + (meeting.summaryGeneratedAt.map { " · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""))
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                        }
                    }
                    .padding(20)
                } else if transcript?.isEmpty ?? true {
                    placeholder("No speech found", systemImage: "waveform.slash",
                                detail: "The recording didn't contain recognisable speech.")
                        .padding(.top, 60)
                } else if activity == nil {
                    placeholder("No summary yet", systemImage: "text.badge.star",
                                detail: "Pick a template and click Summarise. Model: \(preferences.summaryProvider.displayName) — change it in Settings › Summaries.")
                        .padding(.top, 60)
                }
            }
        }
    }

    // MARK: Transcript

    private var transcriptPane: some View {
        VStack(spacing: 0) {
            if let transcript, !transcript.isEmpty {
                HStack(spacing: 8) {
                    speakerChips(transcript)
                    Spacer()
                    if !transcript.segments.contains(where: { $0.speakerID != nil }), meeting.audioDeletedAt == nil {
                        Button("Tell Speakers Apart") { pipeline.identifySpeakers(meeting.id) }
                            .help("Recognise the different voices so you can name them. Runs on this Mac.")
                    }
                    Button("Re-transcribe") { pipeline.transcribe(meeting.id, summarize: false) }
                        .disabled(meeting.audioDeletedAt != nil)
                        .help("Transcribe the whole recording again with the model chosen in Settings › Model — e.g. a larger one for better accuracy. The summary and speaker names are kept.")
                    Button { copy(transcript.timestampedText) } label: { Image(systemName: "doc.on.doc") }
                        .help("Copy transcript")
                }
                .buttonStyle(.bordered)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                if let error = pipeline.speakerErrors[meeting.id] {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
            }
            segmentList(transcript ?? .empty, live: false)
        }
    }

    /// One button per speaker: click to give them a name.
    @ViewBuilder
    private func speakerChips(_ transcript: Transcript) -> some View {
        let keys = transcript.speakerKeys
        if !keys.isEmpty, transcript.hasSpeakers {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(keys, id: \.self) { key in
                        SpeakerChip(label: transcript.label(forKey: key), color: Self.color(forSpeakerKey: key)) { name in
                            pipeline.renameSpeaker(meeting.id, key: key, to: name)
                            loadFiles()
                        }
                    }
                }
            }
            .help("Click a speaker to name them. Names appear in the transcript, summary, exports and answers.")
        }
    }

    static func color(forSpeakerKey key: String) -> Color {
        let palette: [Color] = [.purple, .orange, .teal, .pink, .brown, .indigo, .green, .red]
        switch key {
        case "me": return .accentColor
        case "others": return .purple
        default: return palette[(Int(key.dropFirst()) ?? 0) % palette.count]
        }
    }

    /// Timestamped transcript lines. While `live`, it follows the newest line.
    private func segmentList(_ transcript: Transcript, live: Bool) -> some View {
        let segments = transcript.segments
        return ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if live {
                    Label("Live transcript — updates as the meeting goes on", systemImage: "waveform")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }
                ForEach(segments) { segment in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        if live {
                            Text(Transcript.timestamp(segment.start))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        } else {
                            Button(Transcript.timestamp(segment.start)) { player.play(from: segment.start) }
                                .buttonStyle(.link)
                                .monospacedDigit()
                                .help("Play from here")
                        }
                        if let label = transcript.label(for: segment), let key = transcript.speakerKey(segment) {
                            Text(label)
                                .font(.caption.bold())
                                .foregroundStyle(Self.color(forSpeakerKey: key))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(width: 84, alignment: .leading)
                                .help(label)
                        }
                        Text(segment.text)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 2)
                    .background(isPlaying(segment) ? Color.accentColor.opacity(0.12) : .clear)
                    .id(segment.id)
                }
            }
            .padding(20)
        }
        .onChange(of: segments.count) {
            if live, let last = segments.last {
                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
            }
        }
        }
    }

    private func isPlaying(_ segment: TranscriptSegment) -> Bool {
        player.isPlaying && segment.start <= player.currentTime && player.currentTime < segment.end
    }

    // MARK: Helpers

    private func placeholder(_ title: String, systemImage: String, detail: String) -> some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(detail))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var exportMenu: some View {
        Menu {
            Section("Summary") {
                ForEach(MeetingExporter.Format.allCases) { format in
                    Button(format.rawValue + "…") { export(format, includeTranscript: false) }
                }
            }
            Section("Summary and transcript") {
                ForEach(MeetingExporter.Format.allCases) { format in
                    Button(format.rawValue + "…") { export(format, includeTranscript: true) }
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Export")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func export(_ format: MeetingExporter.Format, includeTranscript: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
        panel.nameFieldStringValue = meeting.title.replacingOccurrences(of: "/", with: "-") + "." + format.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try MeetingExporter.write(format, meeting: meeting, summary: summary,
                                      transcript: includeTranscript ? transcript : nil, to: url)
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn't export the meeting"
            alert.runModal()
        }
    }
}

/// A speaker's name; click to rename.
private struct SpeakerChip: View {
    let label: String
    let color: Color
    let rename: (String) -> Void

    @State private var editing = false
    @State private var name = ""

    var body: some View {
        Button {
            name = label.hasPrefix("Speaker ") || label == "Others" ? "" : label
            editing = true
        } label: {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label).lineLimit(1)
                Image(systemName: "pencil").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Name for \(label)").font(.headline)
                TextField("Name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .onSubmit(save)
                HStack {
                    Spacer()
                    Button("Cancel") { editing = false }
                    Button("Save", action: save).keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
        }
    }

    private func save() {
        rename(name)
        editing = false
    }
}
