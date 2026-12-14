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

    /// Paste the transcript into the frontmost app after transcribing.
    var pasteTranscript: Bool {
        didSet { defaults.set(pasteTranscript, forKey: Keys.pasteTranscript) }
    }

    /// Always copy the transcript to the clipboard.
    var copyToClipboard: Bool {
        didSet { defaults.set(copyToClipboard, forKey: Keys.copyToClipboard) }
    }

    /// Recordings longer than this are saved to a file instead of pasted.
    var pasteLimit: PasteLimit {
        didSet { defaults.set(pasteLimit.rawValue, forKey: Keys.pasteLimit) }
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

    // MARK: Meetings

    /// The user confirmed the one-time notice about recording consent.
    var hasAcknowledgedRecordingConsent: Bool {
        didSet { defaults.set(hasAcknowledgedRecordingConsent, forKey: Keys.hasAcknowledgedRecordingConsent) }
    }

    /// Show a "let everyone know you're recording" reminder at meeting start.
    var remindConsentAtMeetingStart: Bool {
        didSet { defaults.set(remindConsentAtMeetingStart, forKey: Keys.remindConsentAtMeetingStart) }
    }

    /// Record what the Mac plays (the other side of a call) alongside the mic.
    var captureSystemAudio: Bool {
        didSet { defaults.set(captureSystemAudio, forKey: Keys.captureSystemAudio) }
    }

    /// Show a prompt to record when a call app starts using the microphone.
    var offerToRecordCalls: Bool {
        didSet { defaults.set(offerToRecordCalls, forKey: Keys.offerToRecordCalls) }
    }

    /// Tell the voices in a meeting apart (Speaker 1, 2, …) after transcribing.
    var identifySpeakers: Bool {
        didSet { defaults.set(identifySpeakers, forKey: Keys.identifySpeakers) }
    }

    /// Take a meeting's title and attendees from the current calendar event.
    var useCalendarForMeetings: Bool {
        didSet { defaults.set(useCalendarForMeetings, forKey: Keys.useCalendarForMeetings) }
    }

    /// Delete meeting recordings (not transcripts or summaries) this many
    /// days after the meeting; 0 keeps them forever.
    var deleteMeetingAudioAfterDays: Int {
        didSet { defaults.set(deleteMeetingAudioAfterDays, forKey: Keys.deleteMeetingAudioAfterDays) }
    }

    // MARK: Meeting summaries

    var summaryProvider: SummaryProviderKind {
        didSet { defaults.set(summaryProvider.rawValue, forKey: Keys.summaryProvider) }
    }

    /// Default template for new summaries.
    var summaryTemplateID: String {
        didSet { defaults.set(summaryTemplateID, forKey: Keys.summaryTemplateID) }
    }

    /// Language code for summaries, or `SpokenLanguage.autoCode` to match the meeting.
    var summaryLanguage: String {
        didSet { defaults.set(summaryLanguage, forKey: Keys.summaryLanguage) }
    }

    /// Summarise automatically once a meeting is transcribed.
    var autoSummarize: Bool {
        didSet { defaults.set(autoSummarize, forKey: Keys.autoSummarize) }
    }

    var ollamaBaseURL: String {
        didSet { defaults.set(ollamaBaseURL, forKey: Keys.ollamaBaseURL) }
    }

    var ollamaModel: String {
        didSet { defaults.set(ollamaModel, forKey: Keys.ollamaModel) }
    }

    /// e.g. "http://localhost:1234/v1" (LM Studio) or "https://api.openai.com/v1".
    var openAIBaseURL: String {
        didSet { defaults.set(openAIBaseURL, forKey: Keys.openAIBaseURL) }
    }

    var openAIModel: String {
        didSet { defaults.set(openAIModel, forKey: Keys.openAIModel) }
    }

    var claudeModel: String {
        didSet { defaults.set(claudeModel, forKey: Keys.claudeModel) }
    }

    // MARK: Init

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        engine = TranscriptionEngineKind(rawValue: defaults.string(forKey: Keys.engine) ?? "") ?? .whisper
        recordingMode = RecordingMode(rawValue: defaults.string(forKey: Keys.recordingMode) ?? "") ?? .toggle
        language = defaults.string(forKey: Keys.language) ?? SpokenLanguage.autoCode
        whisperModel = defaults.string(forKey: Keys.whisperModel) ?? "base"
        pasteTranscript = defaults.object(forKey: Keys.pasteTranscript) as? Bool ?? true
        copyToClipboard = defaults.object(forKey: Keys.copyToClipboard) as? Bool ?? true
        pasteLimit = PasteLimit(rawValue: defaults.string(forKey: Keys.pasteLimit) ?? "") ?? .threeMinutes
        playFeedbackSound = defaults.object(forKey: Keys.playFeedbackSound) as? Bool ?? true
        selectedMicrophoneID = defaults.string(forKey: Keys.selectedMicrophoneID)
        if let data = defaults.data(forKey: Keys.hotKey),
           let decoded = try? JSONDecoder().decode(HotKey.self, from: data) {
            hotKey = decoded
        } else {
            hotKey = .modifier(.rightOption)
        }
        hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        hasAcknowledgedRecordingConsent = defaults.bool(forKey: Keys.hasAcknowledgedRecordingConsent)
        remindConsentAtMeetingStart = defaults.object(forKey: Keys.remindConsentAtMeetingStart) as? Bool ?? true
        captureSystemAudio = defaults.object(forKey: Keys.captureSystemAudio) as? Bool ?? true
        deleteMeetingAudioAfterDays = defaults.integer(forKey: Keys.deleteMeetingAudioAfterDays)
        offerToRecordCalls = defaults.object(forKey: Keys.offerToRecordCalls) as? Bool ?? true
        useCalendarForMeetings = defaults.bool(forKey: Keys.useCalendarForMeetings)
        identifySpeakers = defaults.object(forKey: Keys.identifySpeakers) as? Bool ?? true
        summaryProvider = SummaryProviderKind(rawValue: defaults.string(forKey: Keys.summaryProvider) ?? "") ?? .appleIntelligence
        summaryTemplateID = defaults.string(forKey: Keys.summaryTemplateID) ?? SummaryTemplate.standard.id
        summaryLanguage = defaults.string(forKey: Keys.summaryLanguage) ?? SpokenLanguage.autoCode
        autoSummarize = defaults.object(forKey: Keys.autoSummarize) as? Bool ?? true
        ollamaBaseURL = defaults.string(forKey: Keys.ollamaBaseURL) ?? "http://localhost:11434"
        ollamaModel = defaults.string(forKey: Keys.ollamaModel) ?? ""
        openAIBaseURL = defaults.string(forKey: Keys.openAIBaseURL) ?? ""
        openAIModel = defaults.string(forKey: Keys.openAIModel) ?? ""
        claudeModel = defaults.string(forKey: Keys.claudeModel) ?? ClaudeProvider.defaultModel
    }

    /// The configured summary model, ready to use.
    func makeSummaryProvider() throws -> SummaryProvider {
        switch summaryProvider {
        case .appleIntelligence:
            return AppleIntelligenceProvider()
        case .ollama:
            guard let url = URL(string: ollamaBaseURL), url.scheme != nil else {
                throw SummaryError("The Ollama address isn't a valid URL.")
            }
            return OllamaProvider(baseURL: url, model: ollamaModel)
        case .openAICompatible:
            guard let url = URL(string: openAIBaseURL), url.scheme != nil else {
                throw SummaryError("Enter the endpoint's base URL in Settings › Summaries.")
            }
            return OpenAICompatibleProvider(baseURL: url, model: openAIModel,
                                            apiKey: Keychain.string(for: SummaryProviderKind.openAICompatible.keychainAccount))
        case .claude:
            return ClaudeProvider(apiKey: Keychain.string(for: SummaryProviderKind.claude.keychainAccount) ?? "",
                                  model: claudeModel.isEmpty ? ClaudeProvider.defaultModel : claudeModel)
        }
    }

    /// The model identifier for the active engine.
    var activeModelIdentifier: String {
        switch engine {
        case .whisper: return whisperModel
        }
    }

    private enum Keys {
        static let engine = "engine"
        static let recordingMode = "recordingMode"
        static let language = "language"
        static let whisperModel = "whisperModel"
        static let pasteTranscript = "pasteTranscript"
        static let copyToClipboard = "copyToClipboard"
        static let pasteLimit = "pasteLimit"
        static let playFeedbackSound = "playFeedbackSound"
        static let selectedMicrophoneID = "selectedMicrophoneID"
        static let hotKey = "hotKey"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let summaryProvider = "summaryProvider"
        static let hasAcknowledgedRecordingConsent = "hasAcknowledgedRecordingConsent"
        static let remindConsentAtMeetingStart = "remindConsentAtMeetingStart"
        static let captureSystemAudio = "captureSystemAudio"
        static let deleteMeetingAudioAfterDays = "deleteMeetingAudioAfterDays"
        static let offerToRecordCalls = "offerToRecordCalls"
        static let useCalendarForMeetings = "useCalendarForMeetings"
        static let identifySpeakers = "identifySpeakers"
        static let summaryTemplateID = "summaryTemplateID"
        static let summaryLanguage = "summaryLanguage"
        static let autoSummarize = "autoSummarize"
        static let ollamaBaseURL = "ollamaBaseURL"
        static let ollamaModel = "ollamaModel"
        static let openAIBaseURL = "openAIBaseURL"
        static let openAIModel = "openAIModel"
        static let claudeModel = "claudeModel"
    }
}
