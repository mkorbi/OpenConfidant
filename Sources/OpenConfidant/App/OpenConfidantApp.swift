import SwiftUI

enum WindowID {
    static let files = "transcribe-files"
}

@main
struct OpenConfidantApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var appState: AppState
    @State private var preferences: Preferences
    @State private var transcription: TranscriptionService
    @State private var models: ModelManager
    @State private var controller: RecordingController
    @State private var queue: TranscriptionQueue

    init() {
        let appState = AppState()
        let preferences = Preferences.shared
        let transcription = TranscriptionService()
        _appState = State(initialValue: appState)
        _preferences = State(initialValue: preferences)
        _transcription = State(initialValue: transcription)
        _models = State(initialValue: ModelManager())
        _controller = State(initialValue: RecordingController(
            appState: appState,
            preferences: preferences,
            transcription: transcription))
        let queue = TranscriptionQueue(transcription: transcription, preferences: preferences)
        _queue = State(initialValue: queue)

        // Recordings left by a crash, a quit mid-recording, or a failed
        // transcription are transcribed now, so nothing is lost.
        let recovered = RecordingStore.recoverLeftoverRecordings()
        if !recovered.isEmpty {
            queue.addRecovered(recovered)
            appState.statusMessage = recovered.count == 1
                ? "Recovered an unfinished recording — transcribing it (see Transcribe Files)."
                : "Recovered \(recovered.count) unfinished recordings — transcribing them (see Transcribe Files)."
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(appState)
                .environment(preferences)
                .environment(controller)
                .environment(transcription)
        } label: {
            Image(systemName: appState.menuBarSymbol)
                .accessibilityLabel("OpenConfidant")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
                .environment(preferences)
                .environment(controller)
                .environment(transcription)
                .environment(models)
        }

        Window("Transcribe Files", id: WindowID.files) {
            FilesView()
                .environment(queue)
        }
        .windowResizability(.contentMinSize)
    }
}
