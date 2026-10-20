import Foundation

/// Which speech-to-text backend is active. Currently Whisper is the only engine;
/// the enum + `TranscriptionEngine` protocol are kept as an extension point.
enum TranscriptionEngineKind: String, CaseIterable, Identifiable, Codable {
    case whisper

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whisper: return "Whisper"
        }
    }

    var subtitle: String {
        switch self {
        case .whisper: return "OpenAI Whisper via WhisperKit (CoreML, on-device)"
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

/// Recordings longer than this are saved as a text file in the Transcripts
/// folder instead of being pasted — nobody wants a meeting dumped at the cursor.
enum PasteLimit: String, CaseIterable, Identifiable, Codable {
    case oneMinute
    case threeMinutes
    case tenMinutes
    case unlimited

    var id: String { rawValue }

    var seconds: TimeInterval? {
        switch self {
        case .oneMinute:    return 60
        case .threeMinutes: return 180
        case .tenMinutes:   return 600
        case .unlimited:    return nil
        }
    }

    var displayName: String {
        switch self {
        case .oneMinute:    return "1 minute"
        case .threeMinutes: return "3 minutes"
        case .tenMinutes:   return "10 minutes"
        case .unlimited:    return "Never — always paste"
        }
    }

    func allowsPaste(duration: TimeInterval) -> Bool {
        guard let seconds else { return true }
        return duration <= seconds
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
