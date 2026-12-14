import SwiftUI

/// The window-style popover shown from the menu-bar icon.
struct MenuBarView: View {
    @Environment(AppState.self) private var appState
    @Environment(Preferences.self) private var preferences
    @Environment(RecordingController.self) private var controller
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            Divider()

            microphonePicker

            recordButton

            if !appState.isRecording {
                meetingButton
            }

            if appState.isRecording {
                LevelMeter(level: appState.inputLevel, active: true)
            } else if appState.recordingState == .transcribing {
                transcriptionProgress
            }

            if !appState.lastTranscript.isEmpty {
                Divider()
                transcriptPreview
            }

            Divider()

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: WindowID.meetings)
            } label: {
                Label("Meetings…", systemImage: "person.2")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: WindowID.files)
            } label: {
                Label("Transcribe Files…", systemImage: "doc.badge.plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.borderless)

            footer
        }
        .padding(14)
        .frame(width: 320)
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: appState.menuBarSymbol)
                .font(.title2)
                .foregroundStyle(appState.isRecording ? .red : .secondary)
                .symbolEffect(.pulse, isActive: appState.isBusy)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("OpenConfidant").font(.headline)
                    if appState.isRecording, let start = appState.recordingStartedAt {
                        Text(timerInterval: start...Date.distantFuture, countsDown: false)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.red)
                    }
                }
                Text(appState.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
    }

    private var microphonePicker: some View {
        @Bindable var prefs = preferences
        return Picker(selection: $prefs.selectedMicrophoneID) {
            Text("System Default").tag(String?.none)
            Divider()
            ForEach(controller.microphones.microphones) { mic in
                Label(mic.name, systemImage: mic.kind.symbol).tag(Optional(mic.uid))
            }
        } label: {
            Label("Microphone", systemImage: "mic")
        }
        .labelsHidden()
        .disabled(appState.isRecording)
    }

    private var recordButton: some View {
        Button(action: controller.toggle) {
            Label(appState.isRecording ? (appState.recordingIsMeeting ? "Stop Meeting" : "Stop") : "Start Recording",
                  systemImage: appState.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
        .tint(appState.isRecording ? .red : .accentColor)
    }

    private var meetingButton: some View {
        Button {
            controller.startMeeting()
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: WindowID.meetings)
        } label: {
            Label("Start Meeting", systemImage: "person.2.wave.2")
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .help("Record a meeting: transcribed and summarised, never pasted")
    }

    @ViewBuilder
    private var transcriptionProgress: some View {
        if let fraction = appState.transcriptionProgress, fraction > 0 {
            ProgressView(value: fraction)
        } else {
            ProgressView().progressViewStyle(.linear)
        }
    }

    private var transcriptPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Last transcript").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(previewText)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
            HStack {
                Button {
                    copyTranscript()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                if let url = appState.lastSavedTranscriptURL {
                    Button {
                        RecordingStore.reveal(url)
                    } label: {
                        Label("Show File", systemImage: "folder")
                    }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    /// Meeting-length transcripts are previewed, not rendered in full here.
    private var previewText: String {
        let text = appState.lastTranscript
        let limit = 1_500
        return text.count > limit ? String(text.prefix(limit)) + " …" : text
    }

    private var footer: some View {
        HStack {
            Button {
                SettingsWindow.open(with: openSettings)
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
            Spacer()
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
            }
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }

    private func copyTranscript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(appState.lastTranscript, forType: .string)
    }
}
