import SwiftUI
import AVFoundation

struct MicrophoneSettingsView: View {
    @Environment(Preferences.self) private var preferences
    @Environment(RecordingController.self) private var controller
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var prefs = preferences

        Form {
            Section {
                Picker(selection: $prefs.selectedMicrophoneID) {
                    Text("System Default").tag(String?.none)
                    ForEach(controller.microphones.microphones) { mic in
                        HStack {
                            Label(mic.name, systemImage: mic.kind.symbol)
                            if mic.uid == controller.microphones.systemDefaultUID {
                                Text("default").foregroundStyle(.secondary)
                            }
                        }
                        .tag(Optional(mic.uid))
                    }
                } label: {
                    Text("Input device")
                }

                LabeledContent("Input level") {
                    LevelMeter(level: appState.inputLevel, active: appState.isRecording)
                        .frame(width: 160)
                }
            } header: {
                HStack {
                    Text("Microphone")
                    Spacer()
                    Button {
                        controller.microphones.refresh()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            } footer: {
                Text("Includes built-in, USB, Bluetooth, and iPhone (Continuity) microphones. The list updates automatically as devices connect.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            permissionSection
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var permissionSection: some View {
        Section("Permission") {
            switch Permissions.microphoneStatus {
            case .authorized:
                Label("Microphone access granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .denied, .restricted:
                VStack(alignment: .leading, spacing: 8) {
                    Label("Microphone access is off", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Open System Settings…") { Permissions.openMicrophoneSettings() }
                }
            case .notDetermined:
                Label("You'll be asked for access on first recording", systemImage: "questionmark.circle")
                    .foregroundStyle(.secondary)
            @unknown default:
                EmptyView()
            }
        }
    }
}
