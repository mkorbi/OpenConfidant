import Foundation

/// Which speech-to-text backend is active.
enum TranscriptionEngineKind: String, CaseIterable, Identifiable, Codable {
    case whisper
    case parakeet

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whisper:  return "Whisper"
        case .parakeet: return "Parakeet"
        }
    }

    var subtitle: String {
        switch self {
        case .whisper:  return "OpenAI Whisper via WhisperKit (CoreML)"
        case .parakeet: return "NVIDIA Parakeet via FluidAudio (CoreML)"
        }
    }
}

/// How the global shortcut drives recording.
enum RecordingMode: String, CaseIterable, Identifiable, Codable {
    /// Press once to start, press again to stop.
    case toggle
    /// Hold the shortcut to record; release to stop and transcribe.
    case holdToRecord

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .toggle:       return "Toggle — press to start, press to stop"
        case .holdToRecord: return "Hold to record — release to stop"
        }
    }
}

/// The lifecycle of a single dictation.
enum RecordingState: Equatable {
    case idle
    case recording
    case transcribing
    case error(String)

    var isRecording: Bool { self == .recording }

    var isBusy: Bool {
        switch self {
        case .recording, .transcribing: return true
        case .idle, .error:             return false
        }
    }
}
