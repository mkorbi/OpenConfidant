import Foundation
import Observation

/// Processes audio files one at a time through the shared transcription
/// service, tracking per-item status. Transcripts are also saved as text files
/// in the Transcripts folder.
@MainActor
@Observable
final class TranscriptionQueue {
    struct Item: Identifiable {
        let id = UUID()
        let url: URL
        /// A dictation recording recovered after a crash or failed transcription.
        /// Its audio lives in our Recordings folder and is deleted once transcribed.
        let isRecovered: Bool
        var status: Status
        var progress: Double?
        var transcriptURL: URL?

        enum Status: Equatable {
            case queued
            case processing
            case done(String)
            case failed(String)
        }

        var displayName: String {
            isRecovered
                ? "Recovered recording · \(url.deletingPathExtension().lastPathComponent)"
                : url.lastPathComponent
        }
    }

    private(set) var items: [Item] = []
    private var isProcessing = false

    private let transcription: TranscriptionService
    private let preferences: Preferences
    private let keepAwake = KeepAwake(reason: "Transcribing audio files")

    init(transcription: TranscriptionService, preferences: Preferences) {
        self.transcription = transcription
        self.preferences = preferences
    }

    var hasItems: Bool { !items.isEmpty }

    func add(urls: [URL]) {
        enqueue(urls.filter(AudioFileLoader.isAudioFile), recovered: false)
    }

    /// Queue dictation recordings recovered at launch.
    func addRecovered(_ urls: [URL]) {
        enqueue(urls, recovered: true)
    }

    func clearFinished() {
        items.removeAll { item in
            switch item.status {
            case .done, .failed:       return true
            case .queued, .processing: return false
            }
        }
    }

    // MARK: Processing

    private func enqueue(_ urls: [URL], recovered: Bool) {
        guard !urls.isEmpty else { return }
        items.append(contentsOf: urls.map { Item(url: $0, isRecovered: recovered, status: .queued) })
        processNext()
    }

    private func processNext() {
        guard !isProcessing else { return }
        guard let index = items.firstIndex(where: { $0.status == .queued }) else {
            keepAwake.end()
            return
        }
        isProcessing = true
        keepAwake.begin()
        items[index].status = .processing
        let item = items[index]
        Task { await process(item) }
    }

    private func process(_ item: Item) async {
        do {
            let text = try await transcription.transcribeFile(
                url: item.url,
                engine: preferences.engine,
                model: preferences.activeModelIdentifier,
                language: preferences.language,
                onProgress: { [weak self] fraction in
                    self?.update(item.id) { $0.progress = fraction }
                }).text

            let transcriptURL = text.isEmpty ? nil : try? RecordingStore.saveTranscript(
                text, baseName: item.url.deletingPathExtension().lastPathComponent)
            update(item.id) {
                $0.status = .done(text)
                $0.transcriptURL = transcriptURL
            }
            // A recovered recording's audio is only ours to delete once its text is safe.
            if item.isRecovered, text.isEmpty || transcriptURL != nil {
                try? FileManager.default.removeItem(at: item.url)
            }
        } catch {
            update(item.id) { $0.status = .failed(error.localizedDescription) }
        }

        isProcessing = false
        processNext()
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }
}
