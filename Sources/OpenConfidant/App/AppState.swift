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

    /// Live input level 0...1 for the menu-bar meter (updated by the recorder later).
    var inputLevel: Double = 0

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
        recordingState = .idle
        statusMessage = transcript.isEmpty ? "No speech detected" : "Done"
    }

    func fail(_ message: String) {
        recordingState = .error(message)
        statusMessage = message
    }
}
