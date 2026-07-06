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

    /// Whether the global shortcut listener is currently active.
    private(set) var shortcutsEnabled = false

    /// The most recent capture (16 kHz mono), retained for debugging/retry.
    private(set) var lastSamples: [Float] = []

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
            try recorder.start(deviceID: deviceID)
            appState.recordingState = .recording
            appState.statusMessage = "Recording…"
            if preferences.playFeedbackSound { SoundFeedback.play(.start) }
        } catch {
            appState.fail(error.localizedDescription)
        }
    }

    func stop() {
        guard appState.isRecording else { return }
        let samples = recorder.stop()
        lastSamples = samples
        appState.inputLevel = 0

        // Require a little audio so we don't run the model on empty input.
        guard samples.count > Int(AudioRecorder.sampleRate * 0.2) else {
            appState.recordingState = .idle
            appState.statusMessage = "No audio captured — check the microphone."
            return
        }

        appState.recordingState = .transcribing
        appState.statusMessage = "Transcribing…"
        Task { await runTranscription(samples: samples) }
    }

    private func runTranscription(samples: [Float]) async {
        do {
            let text = try await transcription.transcribe(
                samples: samples,
                engine: preferences.engine,
                model: preferences.activeModelIdentifier,
                language: preferences.language,
                onStatus: { [weak appState] status in appState?.statusMessage = status })

            appState.finish(transcript: text)
            if preferences.playFeedbackSound { SoundFeedback.play(.stop) }
            deliver(text)
        } catch {
            appState.fail(error.localizedDescription)
        }
    }

    /// Route the finished transcript to the frontmost app and/or the clipboard.
    private func deliver(_ text: String) {
        guard !text.isEmpty else { return }
        if preferences.pasteTranscript {
            // Keep our text on the clipboard too when the user asked to copy it,
            // and target the app the user was working in.
            TextInserter.paste(
                text,
                restoreClipboard: !preferences.copyToClipboard,
                activating: frontmostApp.lastExternalApp)
        } else if preferences.copyToClipboard {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}
