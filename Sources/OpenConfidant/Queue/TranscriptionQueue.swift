import Foundation
import Observation

/// Processes dropped audio files one at a time through the shared transcription
/// service, tracking per-item status.
@MainActor
@Observable
final class TranscriptionQueue {
    struct Item: Identifiable {
        let id = UUID()
        let url: URL
        var status: Status

        enum Status: Equatable {
            case queued
            case processing
            case done(String)
            case failed(String)
        }
    }

    private(set) var items: [Item] = []
    private var isProcessing = false

    private let transcription: TranscriptionService
    private let preferences: Preferences

    init(transcription: TranscriptionService, preferences: Preferences) {
        self.transcription = transcription
        self.preferences = preferences
    }

    var hasItems: Bool { !items.isEmpty }

    func add(urls: [URL]) {
        let audioURLs = urls.filter(AudioFileLoader.isAudioFile)
        guard !audioURLs.isEmpty else { return }
        items.append(contentsOf: audioURLs.map { Item(url: $0, status: .queued) })
        processNext()
    }

    func clearFinished() {
        items.removeAll { item in
            switch item.status {
            case .done, .failed: return true
            case .queued, .processing: return false
            }
        }
    }

    // MARK: Processing

    private func processNext() {
        guard !isProcessing,
              let index = items.firstIndex(where: { $0.status == .queued }) else { return }
        isProcessing = true
        items[index].status = .processing
        let id = items[index].id
        let url = items[index].url
        Task { await process(id: id, url: url) }
    }

    private func process(id: UUID, url: URL) async {
        do {
            // Decode off the main actor so the UI stays responsive.
            let samples = try await Task.detached(priority: .userInitiated) {
                try AudioFileLoader.loadSamples(url: url)
            }.value

            let text = try await transcription.transcribe(
                samples: samples,
                engine: preferences.engine,
                model: preferences.activeModelIdentifier,
                language: preferences.language)

            update(id, to: .done(text))
        } catch {
            update(id, to: .failed(error.localizedDescription))
        }

        isProcessing = false
        processNext()
    }

    private func update(_ id: UUID, to status: Item.Status) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].status = status
    }
}
