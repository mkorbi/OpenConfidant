import SwiftUI

struct GeneralSettingsView: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var prefs = preferences

        Form {
            Section("Recording") {
                Picker("Mode", selection: $prefs.recordingMode) {
                    ForEach(RecordingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Toggle("Play a sound when recording starts and stops", isOn: $prefs.playFeedbackSound)
            }

            Section("Language") {
                Picker("Spoken language", selection: $prefs.language) {
                    Text("Auto-detect").tag(SpokenLanguage.autoCode)
                    Divider()
                    ForEach(SpokenLanguage.common) { language in
                        Text(language.name).tag(language.code)
                    }
                }
                Text("Auto-detect lets the model identify the language from the first few seconds of audio.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Output") {
                Toggle("Paste transcript into the focused app", isOn: $prefs.pasteTranscript)
                Toggle("Also copy transcript to the clipboard", isOn: $prefs.copyToClipboard)
            }
        }
        .formStyle(.grouped)
    }
}
