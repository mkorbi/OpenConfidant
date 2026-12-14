import SwiftUI

enum WindowID {
    static let files = "transcribe-files"
    static let meetings = "meetings"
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
    @State private var meetings: MeetingPipeline
    @State private var callDetector: CallDetector

    init() {
        let appState = AppState()
        let preferences = Preferences.shared
        let transcription = TranscriptionService()
        _appState = State(initialValue: appState)
        _preferences = State(initialValue: preferences)
        _transcription = State(initialValue: transcription)
        _models = State(initialValue: ModelManager())
        let meetings = MeetingPipeline(store: MeetingStore(), transcription: transcription, preferences: preferences)
        _meetings = State(initialValue: meetings)
        let controller = RecordingController(
            appState: appState,
            preferences: preferences,
            transcription: transcription,
            meetings: meetings)
        _controller = State(initialValue: controller)
        let callDetector = CallDetector(
            preferences: preferences,
            isRecording: { appState.isRecording },
            isRecordingMeeting: { appState.recordingIsMeeting },
            startMeeting: { controller.startMeeting() },
            stopMeeting: { if appState.recordingIsMeeting { controller.stop() } })
        callDetector.start()
        _callDetector = State(initialValue: callDetector)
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
        // Meetings interrupted by a quit or crash: finish them now.
        let interrupted = meetings.store.recoverInterrupted()
        interrupted.forEach { meetings.transcribe($0) }
        if !interrupted.isEmpty {
            appState.statusMessage = "Recovered an interrupted meeting — transcribing it (see Meetings)."
        }
        // Old meeting recordings: delete them per Settings › General › Meetings,
        // at launch and hourly while the app runs.
        let store = meetings.store, prefs = preferences
        store.deleteAudio(olderThanDays: prefs.deleteMeetingAudioAfterDays)
        Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { _ = store.deleteAudio(olderThanDays: prefs.deleteMeetingAudioAfterDays) }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(appState)
                .environment(preferences)
                .environment(controller)
                .environment(transcription)
                .environment(meetings)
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

        Window("Meetings", id: WindowID.meetings) {
            MeetingsView()
                .environment(appState)
                .environment(preferences)
                .environment(controller)
                .environment(meetings)
        }
        .windowResizability(.contentMinSize)

        Window("Transcribe Files", id: WindowID.files) {
            FilesView()
                .environment(queue)
        }
        .windowResizability(.contentMinSize)
    }
}
