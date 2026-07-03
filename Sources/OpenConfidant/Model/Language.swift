import Foundation

/// A spoken language the transcription engines can target.
///
/// `code` is an ISO 639-1 code (the identifier Whisper/Parakeet expect).
/// The special ``SpokenLanguage/autoCode`` value means "detect automatically".
///
/// Named `SpokenLanguage` (not `Language`) to avoid clashing with FluidAudio's
/// own `Language` type in the Parakeet engine.
struct SpokenLanguage: Identifiable, Hashable {
    let code: String
    let name: String

    var id: String { code }

    /// Sentinel used throughout the app to request automatic language detection.
    static let autoCode = "auto"

    /// A pragmatic set of well-supported languages. Whisper supports ~99;
    /// this is the shortlist surfaced in the UI (auto-detect covers the rest).
    static let common: [SpokenLanguage] = [
        SpokenLanguage(code: "en", name: "English"),
        SpokenLanguage(code: "es", name: "Spanish"),
        SpokenLanguage(code: "fr", name: "French"),
        SpokenLanguage(code: "de", name: "German"),
        SpokenLanguage(code: "it", name: "Italian"),
        SpokenLanguage(code: "pt", name: "Portuguese"),
        SpokenLanguage(code: "nl", name: "Dutch"),
        SpokenLanguage(code: "ru", name: "Russian"),
        SpokenLanguage(code: "pl", name: "Polish"),
        SpokenLanguage(code: "uk", name: "Ukrainian"),
        SpokenLanguage(code: "tr", name: "Turkish"),
        SpokenLanguage(code: "ar", name: "Arabic"),
        SpokenLanguage(code: "hi", name: "Hindi"),
        SpokenLanguage(code: "zh", name: "Chinese"),
        SpokenLanguage(code: "ja", name: "Japanese"),
        SpokenLanguage(code: "ko", name: "Korean"),
        SpokenLanguage(code: "sv", name: "Swedish"),
        SpokenLanguage(code: "da", name: "Danish"),
        SpokenLanguage(code: "no", name: "Norwegian"),
        SpokenLanguage(code: "fi", name: "Finnish"),
        SpokenLanguage(code: "cs", name: "Czech"),
        SpokenLanguage(code: "el", name: "Greek"),
        SpokenLanguage(code: "he", name: "Hebrew"),
        SpokenLanguage(code: "id", name: "Indonesian"),
        SpokenLanguage(code: "vi", name: "Vietnamese"),
        SpokenLanguage(code: "th", name: "Thai"),
        SpokenLanguage(code: "ro", name: "Romanian"),
        SpokenLanguage(code: "hu", name: "Hungarian"),
    ]

    /// Human-readable name for a stored code (including the auto sentinel).
    static func displayName(for code: String) -> String {
        if code == autoCode { return "Auto-detect" }
        return common.first { $0.code == code }?.name ?? code.uppercased()
    }
}
