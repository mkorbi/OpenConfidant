import SwiftUI

struct GeneralSettingsView: View {
    @Environment(Preferences.self) private var preferences

    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        @Bindable var prefs = preferences

        Form {
            Section("Startup") {
                Toggle("Launch OpenConfidant at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { LaunchAtLogin.setEnabled(launchAtLogin) }
                Button("Show the welcome walkthrough…") {
                    OnboardingController.shared.show()
                }
            }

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

            Section {
                Toggle("Also record the other side of calls (system audio)", isOn: $prefs.captureSystemAudio)
                Toggle("Remind me to ask for consent when a meeting starts", isOn: $prefs.remindConsentAtMeetingStart)
                Picker("Delete meeting recordings after", selection: $prefs.deleteMeetingAudioAfterDays) {
                    Text("Never").tag(0)
                    Text("1 week").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                .help("Only the audio is deleted, once the meeting is transcribed. Transcripts and summaries are kept.")
            } header: {
                Text("Meetings")
            } footer: {
                Text("System audio is what your Mac plays — the other people in Zoom, Teams or a browser call. The transcript then shows who spoke: Me or Others. macOS asks for permission the first time; if Others stays empty, allow OpenConfidant in System Settings › Privacy & Security › Screen & System Audio Recording. Headphones give the cleanest result.\n\nRecording people without their consent can be illegal (in Germany, § 201 StGB). Always tell everyone you're recording.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Paste transcript into the focused app", isOn: $prefs.pasteTranscript)
                Toggle("Also copy transcript to the clipboard", isOn: $prefs.copyToClipboard)
                Picker("Save to a file instead when longer than", selection: $prefs.pasteLimit) {
                    ForEach(PasteLimit.allCases) { limit in
                        Text(limit.displayName).tag(limit)
                    }
                }
                LabeledContent("Saved transcripts") {
                    Button("Show in Finder") { RecordingStore.revealTranscriptsFolder() }
                }
            } header: {
                Text("Output")
            } footer: {
                Text("Long recordings like meetings aren't pasted — their transcript is saved as a text file. Audio is written to disk while you talk, so quitting or a crash doesn't lose it: unfinished recordings are transcribed on next launch.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
    }
}
