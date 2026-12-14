import AVFoundation
import Observation

/// Plays a meeting's recording so transcript lines can be checked by ear.
/// Two-sided meetings have two files (microphone and system audio); they're
/// played together, in sync.
@MainActor
@Observable
final class MeetingAudioPlayer {
    private var players: [AVAudioPlayer] = []
    private var timer: Timer?
    private(set) var urls: [URL] = []
    private(set) var isPlaying = false
    private(set) var currentTime: TimeInterval = 0

    var isLoaded: Bool { !players.isEmpty }
    var duration: TimeInterval { players.map(\.duration).max() ?? 0 }

    func load(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard existing != self.urls else { return }
        stop()
        self.urls = existing
        players = existing.compactMap { try? AVAudioPlayer(contentsOf: $0) }
        players.forEach { $0.prepareToPlay() }
        currentTime = 0
    }

    func togglePlay() {
        if isPlaying { pause() } else { play() }
    }

    func play(from time: TimeInterval? = nil) {
        guard !players.isEmpty else { return }
        let position = time.map { max(0, $0) } ?? currentTime
        // Start every track at the same moment so both sides stay aligned.
        let startAt = players[0].deviceCurrentTime + 0.05
        for player in players {
            player.pause()
            player.currentTime = min(position, player.duration)
            if position < player.duration { player.play(atTime: startAt) }
        }
        currentTime = position
        isPlaying = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        players.forEach { $0.pause() }
        isPlaying = false
        timer?.invalidate()
    }

    func stop() {
        pause()
        players = []
        urls = []
        currentTime = 0
    }

    private func tick() {
        currentTime = players.map(\.currentTime).max() ?? 0
        if !players.contains(where: \.isPlaying) { pause() }
    }
}
