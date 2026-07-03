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
        _queue = State(initialValue: TranscriptionQueue(
            transcription: transcription,
            preferences: preferences))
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
