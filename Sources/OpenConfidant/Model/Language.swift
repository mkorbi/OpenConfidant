import Foundation

/// A spoken language the transcription engines can target.
///
/// `code` is an ISO 639-1 code (the identifier Whisper/Parakeet expect).
/// The special ``Language/autoCode`` value means "detect automatically".
struct Language: Identifiable, Hashable {
    let code: String
    let name: String

    var id: String { code }

    /// Sentinel used throughout the app to request automatic language detection.
    static let autoCode = "auto"

    /// A pragmatic set of well-supported languages. Whisper supports ~99;
    /// this is the shortlist surfaced in the UI (auto-detect covers the rest).
    static let common: [Language] = [
        Language(code: "en", name: "English"),
        Language(code: "es", name: "Spanish"),
        Language(code: "fr", name: "French"),
        Language(code: "de", name: "German"),
        Language(code: "it", name: "Italian"),
        Language(code: "pt", name: "Portuguese"),
        Language(code: "nl", name: "Dutch"),
        Language(code: "ru", name: "Russian"),
        Language(code: "pl", name: "Polish"),
        Language(code: "uk", name: "Ukrainian"),
        Language(code: "tr", name: "Turkish"),
        Language(code: "ar", name: "Arabic"),
        Language(code: "hi", name: "Hindi"),
        Language(code: "zh", name: "Chinese"),
        Language(code: "ja", name: "Japanese"),
        Language(code: "ko", name: "Korean"),
        Language(code: "sv", name: "Swedish"),
        Language(code: "da", name: "Danish"),
        Language(code: "no", name: "Norwegian"),
        Language(code: "fi", name: "Finnish"),
        Language(code: "cs", name: "Czech"),
        Language(code: "el", name: "Greek"),
        Language(code: "he", name: "Hebrew"),
        Language(code: "id", name: "Indonesian"),
        Language(code: "vi", name: "Vietnamese"),
        Language(code: "th", name: "Thai"),
        Language(code: "ro", name: "Romanian"),
        Language(code: "hu", name: "Hungarian"),
    ]

    /// Human-readable name for a stored code (including the auto sentinel).
    static func displayName(for code: String) -> String {
        if code == autoCode { return "Auto-detect" }
        return common.first { $0.code == code }?.name ?? code.uppercased()
    }
}
