import Foundation
import UniformTypeIdentifiers

/// Helpers for the file-transcription queue. Decoding is delegated to the
/// engines (they stream files natively), so this only classifies inputs.
enum AudioFileLoader {
    static func isAudioFile(_ url: URL) -> Bool {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .audio) {
            return true
        }
        let extensions: Set<String> = ["wav", "mp3", "m4a", "aiff", "aif", "caf", "flac", "aac", "mp4", "ogg", "opus", "wma"]
        return extensions.contains(url.pathExtension.lowercased())
    }
}
