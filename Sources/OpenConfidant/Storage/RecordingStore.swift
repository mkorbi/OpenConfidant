import AppKit

/// On-disk locations for recordings (audio captured while dictating) and saved
/// transcripts, under ~/Library/Application Support/OpenConfidant. Application
/// Support isn't privacy-protected, so no extra permission prompts.
enum RecordingStore {
    static var baseDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenConfidant", isDirectory: true)
    }

    static var recordingsDirectory: URL {
        ensure(baseDirectory.appendingPathComponent("Recordings", isDirectory: true))
    }

    static var transcriptsDirectory: URL {
        ensure(baseDirectory.appendingPathComponent("Transcripts", isDirectory: true))
    }

    /// A new, timestamped file URL for a recording.
    static func newRecordingURL(date: Date = Date()) -> URL {
        recordingsDirectory.appendingPathComponent("\(timestamp(date)).wav")
    }

    /// Write `text` to the Transcripts folder as `<baseName>.txt`, never
    /// overwriting an existing transcript.
    @discardableResult
    static func saveTranscript(_ text: String, baseName: String) throws -> URL {
        let url = uniqueURL(in: transcriptsDirectory, baseName: baseName, ext: "txt")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Recordings left behind by a crash, a quit mid-recording, or a failed
    /// transcription. Repairs their headers so they're readable, and deletes
    /// ones with no usable audio.
    static func recoverLeftoverRecordings() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: recordingsDirectory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension.lowercased() == "wav" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                let duration = try? WAVWriter.repairHeader(at: url, sampleRate: Int(AudioRecorder.sampleRate))
                guard let duration, duration >= 0.5 else {
                    try? FileManager.default.removeItem(at: url)
                    return nil
                }
                return url
            }
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func revealTranscriptsFolder() {
        NSWorkspace.shared.open(transcriptsDirectory)
    }

    // MARK: Private

    private static func ensure(_ directory: URL) -> URL {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter.string(from: date)
    }

    private static func uniqueURL(in directory: URL, baseName: String, ext: String) -> URL {
        var url = directory.appendingPathComponent(baseName).appendingPathExtension(ext)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appendingPathComponent("\(baseName) \(counter)").appendingPathExtension(ext)
            counter += 1
        }
        return url
    }
}
