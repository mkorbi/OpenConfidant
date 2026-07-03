import AppKit

/// Small system-sound cues for recording start/stop.
enum SoundFeedback {
    enum Cue {
        case start
        case stop

        fileprivate var soundName: String {
            switch self {
            case .start: return "Tink"
            case .stop:  return "Pop"
            }
        }
    }

    static func play(_ cue: Cue) {
        NSSound(named: cue.soundName)?.play()
    }
}
