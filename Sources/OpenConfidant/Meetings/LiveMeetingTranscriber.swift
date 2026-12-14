import Foundation

/// Transcribes a meeting while it's being recorded, so the transcript grows
/// live and only the last few seconds are left when the meeting stops.
///
/// Every few seconds it reads the audio written since the last chunk from
/// each track's WAV file (the recorders stream to disk), cuts at the quietest
/// moment near the end so no word is split, and transcribes that chunk.
/// The WAV files stay the source of truth: a whole-meeting re-transcription
/// with a bigger model is always possible afterwards.
@MainActor
final class LiveMeetingTranscriber {
    struct Track {
        let url: URL
        let speaker: Speaker?
        var processedFrames = 0
        var transcript = Transcript.empty
    }

    static let sampleRate = AudioRecorder.sampleRate
    /// Wait for at least this much new audio before transcribing a chunk.
    static let minimumChunk: TimeInterval = 20
    /// Never send more than this at once, so a backlog doesn't stall updates.
    static let maximumChunk: TimeInterval = 90
    /// Search this far back from the end for a pause to cut at.
    static let cutSearchWindow: TimeInterval = 4

    /// Transcribes 16 kHz samples in the given language (code or auto).
    typealias Transcribe = ([Float], String) async throws -> Transcript

    private var tracks: [Track]
    private let transcribe: Transcribe
    /// The language to transcribe in. With auto-detect, it's fixed after the
    /// first chunk with speech, so chunks don't flip between languages.
    private var language: String
    private var loop: Task<Void, Never>?

    /// Called with the combined transcript after each chunk.
    var onUpdate: ((Transcript) -> Void)?

    init(tracks: [(url: URL, speaker: Speaker?)], language: String, transcribe: @escaping Transcribe) {
        self.tracks = tracks.map { Track(url: $0.url, speaker: $0.speaker) }
        self.language = language
        self.transcribe = transcribe
    }

    var transcript: Transcript {
        if tracks.count == 2, let me = tracks.first(where: { $0.speaker == .me }), let others = tracks.first(where: { $0.speaker == .others }) {
            return Transcript.merge(me: me.transcript, others: others.transcript)
        }
        return tracks.first?.transcript ?? .empty
    }

    /// Seconds between checks for new audio.
    var pollInterval: TimeInterval = 5

    func start() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64((self?.pollInterval ?? 5) * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                // A failed chunk is retried on the next pass (or in finish()).
                try? await self.processAvailable(final: false)
            }
        }
    }

    /// Stop the live loop, transcribe whatever is left, and return the full
    /// transcript. Call after the recorders have stopped.
    func finish() async throws -> Transcript {
        loop?.cancel()
        await loop?.value
        loop = nil
        try await processAvailable(final: true)
        return transcript
    }

    /// Stop without finishing (the meeting was discarded).
    func cancel() {
        loop?.cancel()
        loop = nil
    }

    // MARK: Chunking

    private func processAvailable(final: Bool) async throws {
        for index in tracks.indices {
            // `final` drains everything, possibly in several chunks.
            repeat {
                let track = tracks[index]
                let available = Self.availableFrames(track.url)
                let pending = available - track.processedFrames
                let minimum = Int(Self.minimumChunk * Self.sampleRate)
                if pending <= 0 || (!final && pending < minimum) { break }

                var end = min(available, track.processedFrames + Int(Self.maximumChunk * Self.sampleRate))
                if end < available || !final {
                    end = Self.quietestCut(track.url, from: track.processedFrames, to: end)
                }
                let samples = Self.readSamples(track.url, from: track.processedFrames, to: end)
                let offset = TimeInterval(track.processedFrames) / Self.sampleRate

                if Self.hasSound(samples) {
                    let chunk = try await transcribe(samples, language)
                    if language == SpokenLanguage.autoCode, !chunk.segments.isEmpty, let detected = chunk.language {
                        language = detected
                    }
                    let shifted = chunk.segments.map { segment -> TranscriptSegment in
                        var s = segment
                        s.start += offset
                        s.end += offset
                        s.speaker = track.speaker
                        return s
                    }
                    tracks[index].transcript.segments.append(contentsOf: shifted)
                    tracks[index].transcript.language = tracks[index].transcript.language ?? chunk.language
                }
                tracks[index].processedFrames = end
                onUpdate?(transcript)
            } while final
        }
    }

    // MARK: Reading the growing WAV files

    /// Whole 16-bit frames written so far.
    static func availableFrames(_ url: URL) -> Int {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        return max(0, size - WAVWriter.headerSize) / 2
    }

    static func readSamples(_ url: URL, from start: Int, to end: Int) -> [Float] {
        guard end > start, let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(WAVWriter.headerSize + start * 2))
            guard let data = try handle.read(upToCount: (end - start) * 2) else { return [] }
            return data.withUnsafeBytes { raw in
                raw.bindMemory(to: Int16.self).map { Float(Int16(littleEndian: $0)) / 32768 }
            }
        } catch {
            return []
        }
    }

    /// The end of the quietest 300 ms window in the last few seconds before
    /// `end`, so a chunk ends in a pause rather than mid-word.
    static func quietestCut(_ url: URL, from start: Int, to end: Int) -> Int {
        let window = Int(0.3 * sampleRate)
        let searchStart = max(start + window, end - Int(cutSearchWindow * sampleRate))
        guard end - searchStart > window else { return end }
        let samples = readSamples(url, from: searchStart, to: end)
        var bestEnd = end
        var bestEnergy = Float.greatestFiniteMagnitude
        var offset = 0
        while offset + window <= samples.count {
            var energy: Float = 0
            for i in offset..<(offset + window) { energy += samples[i] * samples[i] }
            if energy < bestEnergy {
                bestEnergy = energy
                bestEnd = searchStart + offset + window / 2
            }
            offset += window / 3
        }
        return bestEnd
    }

    /// Skip pure silence (e.g. nobody on the call is talking): it costs time
    /// and invites Whisper's hallucinations.
    static func hasSound(_ samples: [Float]) -> Bool {
        guard !samples.isEmpty else { return false }
        let energy = samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count)
        return energy.squareRoot() > 0.002
    }
}
