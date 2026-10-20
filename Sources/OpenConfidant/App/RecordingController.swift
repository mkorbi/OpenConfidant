import Foundation
import AppKit
import Observation

/// Coordinates microphone selection, capture, and transcription. Owns the audio
/// components and publishes state into ``AppState``.
@MainActor
@Observable
final class RecordingController {
    let microphones = MicrophoneManager()

    private let recorder = AudioRecorder()
    private let transcription: TranscriptionService
    private let appState: AppState
    private let preferences: Preferences
    private let shortcuts: ShortcutManager
    private let frontmostApp = FrontmostAppTracker()
    private let keepAwake = KeepAwake(reason: "Recording and transcribing dictation")

    /// Whether the global shortcut listener is currently active.
    private(set) var shortcutsEnabled = false

    init(appState: AppState, preferences: Preferences, transcription: TranscriptionService) {
        self.appState = appState
        self.preferences = preferences
        self.transcription = transcription
        self.shortcuts = ShortcutManager(config: preferences.hotKey)

        recorder.onLevel = { [weak appState] level in
            appState?.inputLevel = Double(level)
        }
        shortcuts.onPress = { [weak self] in
            Task { @MainActor in self?.handleShortcutPress() }
        }
        shortcuts.onRelease = { [weak self] in
            Task { @MainActor in self?.handleShortcutRelease() }
        }

        // Try to activate silently if Accessibility was already granted.
        enableShortcuts(prompt: false)

        // Retry when onboarding reports Accessibility was just granted.
        NotificationCenter.default.addObserver(forName: .shortcutsShouldReactivate, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.enableShortcuts(prompt: false) }
        }

        // Also retry whenever the app becomes active (e.g. the user returns after
        // granting Accessibility in System Settings) so the shortcut "just works"
        // without needing to click Enable.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.shortcutsEnabled else { return }
                self.enableShortcuts(prompt: false)
            }
        }
    }

    // MARK: Global shortcut

    /// (Re)activate the global shortcut listener. Set `prompt` to show the
    /// Accessibility permission dialog when not yet trusted.
    func enableShortcuts(prompt: Bool) {
        if !Permissions.accessibilityTrusted {
            _ = Permissions.ensureAccessibility(prompt: prompt)
        }
        do {
            try shortcuts.start()
            shortcutsEnabled = shortcuts.isRunning
        } catch {
            shortcutsEnabled = false
        }
    }

    /// Re-read the configured shortcut after the user changes it in Settings.
    func applyHotKey() {
        shortcuts.update(config: preferences.hotKey)
    }

    private func handleShortcutPress() {
        switch preferences.recordingMode {
        case .toggle:       toggle()
        case .holdToRecord: start()
        }
    }

    private func handleShortcutRelease() {
        if preferences.recordingMode == .holdToRecord {
            stop()
        }
    }

    /// Start or stop, depending on current state. Wired to the menu-bar button
    /// and (later) the global shortcut.
    func toggle() {
        if appState.isRecording {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !appState.isBusy else { return }
        Task { await beginRecording() }
    }

    private func beginRecording() async {
        guard await Permissions.ensureMicrophone() else {
            appState.fail("Microphone access is off. Turn it on in System Settings › Privacy & Security › Microphone.")
            return
        }
        do {
            let deviceID = microphones.resolveDeviceID(uid: preferences.selectedMicrophoneID)
            let startedAt = Date()
            // Audio streams to disk as it's captured: flat memory, crash-safe.
            try recorder.start(deviceID: deviceID, fileURL: RecordingStore.newRecordingURL(date: startedAt))
            keepAwake.begin()
            appState.recordingStartedAt = startedAt
            appState.recordingState = .recording
            appState.statusMessage = "Recording…"
            if preferences.playFeedbackSound { SoundFeedback.play(.start) }
        } catch {
            appState.fail(error.localizedDescription)
        }
    }

    func stop() {
        guard appState.isRecording else { return }
        let recording = recorder.stop()
        appState.inputLevel = 0
        appState.recordingStartedAt = nil

        // Require a little audio so we don't run the model on empty input.
        guard let recording, recording.duration >= 0.2 else {
            if let recording { try? FileManager.default.removeItem(at: recording.url) }
            keepAwake.end()
            appState.recordingState = .idle
            appState.statusMessage = "No audio captured — check the microphone."
            return
        }

        appState.recordingState = .transcribing
        appState.transcriptionProgress = nil
        appState.statusMessage = recording.writeError.map { "Transcribing (some audio couldn't be saved: \($0))…" }
            ?? "Transcribing…"
        Task { await runTranscription(recording) }
    }

    private func runTranscription(_ recording: RecordingResult) async {
        defer {
            keepAwake.end()
            appState.transcriptionProgress = nil
        }
        do {
            let text = try await transcription.transcribeFile(
                url: recording.url,
                engine: preferences.engine,
                model: preferences.activeModelIdentifier,
                language: preferences.language,
                onStatus: { [weak appState] status in appState?.statusMessage = status },
                onProgress: { [weak appState] fraction in appState?.transcriptionProgress = fraction })

            appState.finish(transcript: text)
            if preferences.playFeedbackSound { SoundFeedback.play(.stop) }
            // Only drop the audio once the text is safely delivered.
            if deliver(text, for: recording) {
                try? FileManager.default.removeItem(at: recording.url)
            }
        } catch {
            // Keep the audio so nothing is lost — it's retried on next launch.
            appState.fail("Transcription failed (\(error.localizedDescription)). The recording was kept and will be retried next launch.")
        }
    }

    /// Short recordings go to the focused app and/or the clipboard; long ones
    /// (meetings) are saved as a text file instead of pasted. Returns whether
    /// the transcript is safely delivered.
    private func deliver(_ text: String, for recording: RecordingResult) -> Bool {
        appState.lastSavedTranscriptURL = nil
        guard !text.isEmpty else { return true }

        if preferences.pasteLimit.allowsPaste(duration: recording.duration) {
            if preferences.pasteTranscript {
                // Keep our text on the clipboard too when the user asked to copy
                // it, and target the app the user was working in.
                TextInserter.paste(
                    text,
                    restoreClipboard: !preferences.copyToClipboard,
                    activating: frontmostApp.lastExternalApp)
            } else if preferences.copyToClipboard {
                copyToClipboard(text)
            }
            return true
        }

        if preferences.copyToClipboard { copyToClipboard(text) }
        do {
            let url = try RecordingStore.saveTranscript(
                text, baseName: recording.url.deletingPathExtension().lastPathComponent)
            appState.lastSavedTranscriptURL = url
            appState.statusMessage = "Saved \(Self.format(recording.duration)) transcript"
                + (preferences.copyToClipboard ? " · copied to clipboard" : "")
            return true
        } catch {
            appState.statusMessage = "Couldn't save the transcript: \(error.localizedDescription)"
            return false
        }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private static func format(_ duration: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = duration >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: duration) ?? "\(Int(duration))s"
    }
}
