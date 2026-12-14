import Foundation
import SpeakerKit
import WhisperKit

/// Tells the voices in a meeting apart with SpeakerKit (pyannote models,
/// on-device via Core ML; downloaded once on first use).
///
/// Two-sided calls: the Others track is split into Speaker 1, 2, …
/// (Me is already known). In-person meetings: the single microphone track
/// is split. Each transcript segment gets the voice that talks most during it.
@MainActor
final class SpeakerIdentifier {
    /// One stretch of speech by one voice, from the diarizer.
    struct Turn: Equatable {
        let start: Double
        let end: Double
        let speaker: Int
    }

    private var kit: SpeakerKit?
    private var loading: Task<SpeakerKit, Error>?

    func identify(_ transcript: Transcript, audio: URL, systemAudio: URL?) async throws -> Transcript {
        let twoSided = systemAudio.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let url = twoSided ? systemAudio! : audio
        guard FileManager.default.fileExists(atPath: url.path) else { return transcript }

        let samples = try await Task.detached(priority: .userInitiated) {
            try AudioProcessor.loadAudioAsFloatArray(fromPath: url.path)
        }.value
        guard samples.count > Int(AudioRecorder.sampleRate) * 2 else { return transcript }

        let kit = try await loadKit()
        try Task.checkCancellation()
        let result = try await kit.diarize(audioArray: samples)
        let turns = result.segments.compactMap { segment -> Turn? in
            guard let id = segment.speaker.speakerIds.first else { return nil }
            return Turn(start: Double(segment.startTime), end: Double(segment.endTime), speaker: id)
        }
        return Self.assign(turns, to: transcript, track: twoSided ? .others : nil)
    }

    private func loadKit() async throws -> SpeakerKit {
        if let kit { return kit }
        if let loading { return try await loading.value }
        let task = Task { try await SpeakerKit(PyannoteConfig(download: true, load: true, verbose: false)) }
        loading = task
        defer { loading = nil }
        let kit = try await task.value
        self.kit = kit
        return kit
    }

    // MARK: Assigning voices to transcript lines

    /// Give each segment of `track` (nil = all segments, for mic-only
    /// meetings) the voice with the most overlap, or the nearest voice
    /// within a second. Voices are renumbered in order of first speaking.
    /// Names the user already gave are kept when the voice keeps its number.
    nonisolated static func assign(_ turns: [Turn], to transcript: Transcript, track: Speaker?) -> Transcript {
        var result = transcript
        var raw: [Int?] = []
        for segment in transcript.segments {
            guard segment.speaker == track else { raw.append(nil); continue }
            var overlap: [Int: Double] = [:]
            for turn in turns {
                let shared = min(segment.end, turn.end) - max(segment.start, turn.start)
                if shared > 0 { overlap[turn.speaker, default: 0] += shared }
            }
            if let best = overlap.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) {
                raw.append(best.key)
            } else {
                let middle = (segment.start + segment.end) / 2
                let nearest = turns.min { distance($0, middle) < distance($1, middle) }
                raw.append(nearest.flatMap { distance($0, middle) <= 1 ? $0.speaker : nil })
            }
        }
        // Renumber by first appearance: Speaker 1 is whoever talks first.
        var numbers: [Int: Int] = [:]
        for id in raw.compactMap({ $0 }) where numbers[id] == nil { numbers[id] = numbers.count }
        for index in result.segments.indices {
            result.segments[index].speakerID = raw[index].flatMap { numbers[$0] }
        }
        // Drop names for voices that no longer exist.
        if let names = result.speakerNames {
            let keys = Set(result.speakerKeys)
            result.speakerNames = names.filter { keys.contains($0.key) || $0.key == "me" }
        }
        return result
    }

    nonisolated private static func distance(_ turn: Turn, _ time: Double) -> Double {
        time < turn.start ? turn.start - time : time > turn.end ? time - turn.end : 0
    }
}
