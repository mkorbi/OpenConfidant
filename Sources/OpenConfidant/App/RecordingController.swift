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
    private let systemRecorder = SystemAudioRecorder()
    private let transcription: TranscriptionService
    private let meetings: MeetingPipeline
    private let appState: AppState
    private let preferences: Preferences
    private let shortcuts: ShortcutManager
    private let frontmostApp = FrontmostAppTracker()
    private let keepAwake = KeepAwake(reason: "Recording and transcribing dictation")

    /// Whether the global shortcut listener is currently active.
    private(set) var shortcutsEnabled = false

    /// The meeting being recorded, if the current recording is a meeting.
    private(set) var activeMeetingID: UUID?

    init(appState: AppState, preferences: Preferences, transcription: TranscriptionService, meetings: MeetingPipeline) {
        self.appState = appState
        self.preferences = preferences
        self.transcription = transcription
        self.meetings = meetings
        self.shortcuts = ShortcutManager(config: preferences.hotKey)

        recorder.onLevel = { [weak appState] level in
            appState?.inputLevel = Double(level)
        }
        recorder.onInputLost = { [weak self] message in
            MainActor.assumeIsolated { self?.inputLost(message) }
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
        // The dictation shortcut must not end a meeting by accident.
        guard activeMeetingID == nil else { return }
        switch preferences.recordingMode {
        case .toggle:       toggle()
        case .holdToRecord: start()
        }
    }

    private func handleShortcutRelease() {
        if activeMeetingID == nil, preferences.recordingMode == .holdToRecord {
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

    /// Starts a new recording. Allowed while earlier recordings are still
    /// transcribing — they finish in the background, one after another.
    func start() {
        guard !appState.isRecording else { return }
        Task { await beginRecording(meeting: false) }
    }

    /// Record a meeting: no paste; it's saved to the meeting library,
    /// transcribed, and summarised.
    func startMeeting() {
        guard !appState.isRecording else { return }
        guard preferences.hasAcknowledgedRecordingConsent || confirmRecordingConsent() else { return }
        Task { await beginRecording(meeting: true) }
    }

    /// One-time notice before the first meeting recording. Returns whether
    /// the user chose to go ahead.
    private func confirmRecordingConsent() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Ask before you record"
        alert.informativeText = """
            Recording a conversation without the consent of everyone taking part can be illegal. \
            In Germany, for example, it can be a criminal offence (§ 201 StGB).

            Before you record a meeting, tell everyone that you're recording and make sure they agree. \
            OpenConfidant keeps the recording and transcript on this Mac.
            """
        alert.addButton(withTitle: "Everyone Agrees — Start")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        preferences.hasAcknowledgedRecordingConsent = true
        return true
    }

    private func beginRecording(meeting isMeeting: Bool) async {
        guard await Permissions.ensureMicrophone() else {
            appState.fail("Microphone access is off. Turn it on in System Settings › Privacy & Security › Microphone.")
            return
        }
        do {
            let deviceID = microphones.resolveDeviceID(uid: preferences.selectedMicrophoneID)
            let startedAt = Date()
            var meeting: Meeting?
            let fileURL: URL
            if isMeeting {
                var created = try meetings.store.create(startedAt: startedAt)
                if preferences.useCalendarForMeetings, let event = CalendarLookup.shared.event(at: startedAt) {
                    meetings.store.update(created.id) {
                        $0.title = event.title
                        $0.titleIsCustom = true
                        $0.attendees = event.attendees.isEmpty ? nil : event.attendees
                    }
                    created = meetings.store.meeting(id: created.id) ?? created
                }
                meeting = created
                fileURL = meetings.store.audioURL(for: created.id)
            } else {
                fileURL = RecordingStore.newRecordingURL(date: startedAt)
            }
            // Audio streams to disk as it's captured: flat memory, crash-safe.
            do {
                try recorder.start(deviceID: deviceID, fileURL: fileURL)
            } catch {
                if let meeting { meetings.store.delete(meeting.id) }
                throw error
            }
            // The other side of the call. If it can't be captured, the
            // meeting still records your microphone.
            var systemAudioNote: String?
            if let meeting, preferences.captureSystemAudio {
                do {
                    try systemRecorder.start(fileURL: meetings.store.systemAudioURL(for: meeting.id))
                } catch {
                    systemAudioNote = "Recording your microphone only — \(error.localizedDescription)"
                }
            }
            if let meeting {
                meetings.store.update(meeting.id) { $0.hasSystemAudio = self.systemRecorder.isRunning }
            }
            activeMeetingID = meeting?.id
            appState.recordingIsMeeting = isMeeting
            keepAwake.begin()
            appState.recordingStartedAt = startedAt
            appState.recordingState = .recording
            appState.statusMessage = !isMeeting ? "Recording…"
                : preferences.remindConsentAtMeetingStart ? "Recording meeting — let everyone know you're recording."
                : "Recording meeting…"
            if let systemAudioNote { appState.statusMessage = systemAudioNote }
            if let meeting { meetings.startLive(meeting.id) }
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
        appState.recordingIsMeeting = false

        if let meetingID = activeMeetingID {
            activeMeetingID = nil
            finishMeeting(meetingID, recording: recording, system: systemRecorder.stop())
            return
        }

        // Require a little audio so we don't run the model on empty input.
        guard let recording, recording.duration >= 0.2 else {
            if let recording { try? FileManager.default.removeItem(at: recording.url) }
            keepAwake.end()
            appState.settleAfterRecording("No audio captured — check the microphone.")
            return
        }

        appState.pendingTranscriptions += 1
        appState.recordingState = .transcribing
        appState.transcriptionProgress = nil
        appState.statusMessage = recording.writeError.map { "Transcribing (some audio couldn't be saved: \($0))…" }
            ?? "Transcribing…"
        Task { await runTranscription(recording) }
    }

    private func finishMeeting(_ id: UUID, recording: RecordingResult?, system: RecordingResult?) {
        keepAwake.end()
        if let system, system.duration < 1 {
            try? FileManager.default.removeItem(at: system.url)
            meetings.store.update(id) { $0.hasSystemAudio = false }
        }
        guard let recording, recording.duration >= 1 else {
            meetings.discardLive(id)
            if let system { try? FileManager.default.removeItem(at: system.url) }
            meetings.store.delete(id)
            appState.settleAfterRecording("No audio captured — check the microphone.")
            return
        }
        meetings.store.update(id) {
            $0.duration = max(recording.duration, system?.duration ?? 0)
            $0.status = .needsTranscription
        }
        appState.settleAfterRecording((recording.writeError ?? system?.writeError).map { "Meeting saved, but some audio couldn't be written: \($0)" }
            ?? "Meeting saved — transcribing and summarising (see Meetings).")
        meetings.finishRecording(id)
    }

    /// The microphone vanished and couldn't be recovered: keep what was
    /// captured and transcribe it rather than recording silence.
    private func inputLost(_ message: String) {
        guard appState.isRecording else { return }
        stop()
        appState.statusMessage = message + " Transcribing what was recorded…"
    }

    private func runTranscription(_ recording: RecordingResult) async {
        defer {
            keepAwake.end()
            if !appState.isRecording { appState.transcriptionProgress = nil }
        }
        do {
            let text = try await transcription.transcribeFile(
                url: recording.url,
                engine: preferences.engine,
                model: preferences.activeModelIdentifier,
                language: preferences.language,
                onStatus: { [weak appState] status in appState?.transcriptionStatus(status) },
                onProgress: { [weak appState] fraction in appState?.transcriptionProgress = fraction }).text

            appState.pendingTranscriptions -= 1
            appState.finish(transcript: text)
            if preferences.playFeedbackSound, !appState.isRecording { SoundFeedback.play(.stop) }
            // Only drop the audio once the text is safely delivered.
            if deliver(text, for: recording) {
                try? FileManager.default.removeItem(at: recording.url)
            }
        } catch {
            appState.pendingTranscriptions -= 1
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
            appState.transcriptionStatus("Saved \(Self.format(recording.duration)) transcript"
                + (preferences.copyToClipboard ? " · copied to clipboard" : ""))
            return true
        } catch {
            appState.transcriptionStatus("Couldn't save the transcript: \(error.localizedDescription)")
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
