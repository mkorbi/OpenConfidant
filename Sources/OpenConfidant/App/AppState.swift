import Foundation
import Observation

/// Central, observable UI state for the running app.
///
/// This holds transient, in-memory state (are we recording? what's the last
/// transcript?). Persistent user settings live in ``Preferences``, and the
/// capture/transcription pipeline is driven by ``RecordingController``, which
/// publishes into these fields.
@MainActor
@Observable
final class AppState {
    var recordingState: RecordingState = .idle
    var statusMessage: String = "Ready"
    var lastTranscript: String = ""

    /// Live input level 0...1 for the menu-bar meter.
    var inputLevel: Double = 0

    /// Whether the current recording is a meeting (vs. dictation).
    var recordingIsMeeting = false

    /// When the current recording started (drives the elapsed-time display).
    var recordingStartedAt: Date?

    /// Transcription progress 0...1, or nil when not yet known.
    var transcriptionProgress: Double?

    /// Recordings handed to the transcriber and not finished yet. A new
    /// recording may start while these run in the background.
    var pendingTranscriptions = 0

    /// The text file the last long transcript was saved to, if any.
    var lastSavedTranscriptURL: URL?

    var isRecording: Bool { recordingState.isRecording }
    var isBusy: Bool { recordingState.isBusy }

    /// SF Symbol reflecting the current state, shown in the menu bar.
    var menuBarSymbol: String {
        switch recordingState {
        case .idle:         return "waveform"
        case .recording:    return "waveform.circle.fill"
        case .transcribing: return "ellipsis.circle"
        case .error:        return "exclamationmark.triangle.fill"
        }
    }

    // MARK: State updates (called by RecordingController / TranscriptionService)

    /// Called by the transcription pipeline when text is ready.
    func finish(transcript: String) {
        lastTranscript = transcript
        guard !isRecording else { return } // don't disturb a newer recording
        recordingState = pendingTranscriptions > 0 ? .transcribing : .idle
        statusMessage = transcript.isEmpty ? "No speech detected" : "Done"
    }

    func fail(_ message: String) {
        guard !isRecording else { return } // don't disturb a newer recording
        recordingState = .error(message)
        statusMessage = message
    }

    /// Status text from background transcription; hidden while recording.
    func transcriptionStatus(_ message: String) {
        guard !isRecording else { return }
        statusMessage = message
    }

    /// Where to land after a recording ends without producing a job.
    func settleAfterRecording(_ message: String) {
        recordingState = pendingTranscriptions > 0 ? .transcribing : .idle
        statusMessage = message
    }
}
