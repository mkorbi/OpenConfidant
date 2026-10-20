import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The "Transcribe Files" window: drop audio files to queue them for
/// transcription with the active model. Transcripts are also saved as text
/// files in the Transcripts folder.
struct FilesView: View {
    @Environment(TranscriptionQueue.self) private var queue

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 12) {
            dropZone

            if queue.hasItems {
                List(queue.items) { item in
                    ItemRow(item: item)
                }
                .listStyle(.inset)
                .frame(minHeight: 180)

                HStack {
                    Button("Add Files…", action: openPanel)
                    Button("Show Transcripts Folder") { RecordingStore.revealTranscriptsFolder() }
                    Spacer()
                    Button("Clear Finished") { queue.clearFinished() }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 460, minHeight: 320)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
            .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.5))
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear))
            .frame(height: queue.hasItems ? 80 : 160)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "waveform.and.magnifyingglass")
                        .font(.system(size: queue.hasItems ? 22 : 34))
                        .foregroundStyle(.secondary)
                    Text("Drop audio files here to transcribe")
                        .foregroundStyle(.secondary)
                    if !queue.hasItems {
                        Button("Choose Files…", action: openPanel)
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 4)
                    }
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                queue.add(urls: urls)
                return true
            } isTargeted: { isTargeted = $0 }
    }

    private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .wav, .mp3, .aiff]
        if panel.runModal() == .OK {
            queue.add(urls: panel.urls)
        }
    }
}

private struct ItemRow: View {
    let item: TranscriptionQueue.Item

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            statusIcon
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName).fontWeight(.medium).lineLimit(1)
                content
            }
            Spacer()
            if case .done(let text) = item.status, !text.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy transcript")
            }
            if let transcriptURL = item.transcriptURL {
                Button {
                    RecordingStore.reveal(transcriptURL)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Show transcript file in Finder")
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.status {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .processing:
            ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch item.status {
        case .queued:
            Text("Queued").font(.caption).foregroundStyle(.secondary)
        case .processing:
            if let progress = item.progress, progress > 0 {
                ProgressView(value: progress)
            } else {
                Text("Transcribing…").font(.caption).foregroundStyle(.secondary)
            }
        case .done(let text):
            Text(text.isEmpty ? "No speech detected" : text)
                .font(.callout)
                .foregroundStyle(text.isEmpty ? .secondary : .primary)
                .lineLimit(6)
                .textSelection(.enabled)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.red)
        }
    }
}
