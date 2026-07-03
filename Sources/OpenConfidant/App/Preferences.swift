import Foundation
import Observation

/// User-facing settings, persisted to `UserDefaults` and observable by SwiftUI.
///
/// A single shared instance is injected into the environment so both the menu
/// bar and the Settings window edit the same source of truth.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()

    private let defaults: UserDefaults

    // MARK: Stored settings

    var engine: TranscriptionEngineKind {
        didSet { defaults.set(engine.rawValue, forKey: Keys.engine) }
    }

    var recordingMode: RecordingMode {
        didSet { defaults.set(recordingMode.rawValue, forKey: Keys.recordingMode) }
    }

    /// ISO 639-1 code, or `SpokenLanguage.autoCode` for auto-detection.
    var language: String {
        didSet { defaults.set(language, forKey: Keys.language) }
    }

    /// Selected Whisper model identifier (e.g. "base", "large-v3").
    var whisperModel: String {
        didSet { defaults.set(whisperModel, forKey: Keys.whisperModel) }
    }

    /// Selected Parakeet model version identifier.
    var parakeetModel: String {
        didSet { defaults.set(parakeetModel, forKey: Keys.parakeetModel) }
    }

    /// Paste the transcript into the frontmost app after transcribing.
    var pasteTranscript: Bool {
        didSet { defaults.set(pasteTranscript, forKey: Keys.pasteTranscript) }
    }

    /// Always copy the transcript to the clipboard.
    var copyToClipboard: Bool {
        didSet { defaults.set(copyToClipboard, forKey: Keys.copyToClipboard) }
    }

    /// Play a subtle start/stop sound.
    var playFeedbackSound: Bool {
        didSet { defaults.set(playFeedbackSound, forKey: Keys.playFeedbackSound) }
    }

    /// `AVCaptureDevice.uniqueID` of the chosen microphone, or nil for system default.
    var selectedMicrophoneID: String? {
        didSet { defaults.set(selectedMicrophoneID, forKey: Keys.selectedMicrophoneID) }
    }

    /// The global shortcut that starts/stops dictation.
    var hotKey: HotKey {
        didSet { defaults.set(try? JSONEncoder().encode(hotKey), forKey: Keys.hotKey) }
    }

    /// Whether the first-run onboarding walkthrough has been completed.
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    // MARK: Init

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        engine = TranscriptionEngineKind(rawValue: defaults.string(forKey: Keys.engine) ?? "") ?? .whisper
        recordingMode = RecordingMode(rawValue: defaults.string(forKey: Keys.recordingMode) ?? "") ?? .toggle
        language = defaults.string(forKey: Keys.language) ?? SpokenLanguage.autoCode
        whisperModel = defaults.string(forKey: Keys.whisperModel) ?? "base"
        parakeetModel = defaults.string(forKey: Keys.parakeetModel) ?? "v3"
        pasteTranscript = defaults.object(forKey: Keys.pasteTranscript) as? Bool ?? true
        copyToClipboard = defaults.object(forKey: Keys.copyToClipboard) as? Bool ?? true
        playFeedbackSound = defaults.object(forKey: Keys.playFeedbackSound) as? Bool ?? true
        selectedMicrophoneID = defaults.string(forKey: Keys.selectedMicrophoneID)
        if let data = defaults.data(forKey: Keys.hotKey),
           let decoded = try? JSONDecoder().decode(HotKey.self, from: data) {
            hotKey = decoded
        } else {
            hotKey = .modifier(.rightOption)
        }
        hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
    }

    /// The model identifier for whichever engine is currently active.
    var activeModelIdentifier: String {
        switch engine {
        case .whisper:  return whisperModel
        case .parakeet: return parakeetModel
        }
    }

    private enum Keys {
        static let engine = "engine"
        static let recordingMode = "recordingMode"
        static let language = "language"
        static let whisperModel = "whisperModel"
        static let parakeetModel = "parakeetModel"
        static let pasteTranscript = "pasteTranscript"
        static let copyToClipboard = "copyToClipboard"
        static let playFeedbackSound = "playFeedbackSound"
        static let selectedMicrophoneID = "selectedMicrophoneID"
        static let hotKey = "hotKey"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
    }
}
