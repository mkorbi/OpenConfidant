import SwiftUI

/// The window-style popover shown from the menu-bar icon.
struct MenuBarView: View {
    @Environment(AppState.self) private var appState
    @Environment(Preferences.self) private var preferences
    @Environment(RecordingController.self) private var controller
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var prefs = preferences

        VStack(alignment: .leading, spacing: 12) {
            header

            Divider()

            Picker("Engine", selection: $prefs.engine) {
                ForEach(TranscriptionEngineKind.allCases) { engine in
                    Text(engine.displayName).tag(engine)
                }
            }
            .pickerStyle(.segmented)

            microphonePicker

            recordButton

            if appState.isRecording {
                LevelMeter(level: appState.inputLevel, active: true)
            }

            if !appState.lastTranscript.isEmpty {
                Divider()
                transcriptPreview
            }

            Divider()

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
                Text("OpenConfidant").font(.headline)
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
            Label(appState.isRecording ? "Stop" : "Start Recording",
                  systemImage: appState.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
        .tint(appState.isRecording ? .red : .accentColor)
        .disabled(appState.recordingState == .transcribing)
    }

    private var transcriptPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Last transcript").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(appState.lastTranscript)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
            Button {
                copyTranscript()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var footer: some View {
        HStack {
            SettingsLink {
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
