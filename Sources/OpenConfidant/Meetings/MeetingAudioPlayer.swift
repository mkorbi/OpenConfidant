import AVFoundation
import Observation

/// Plays a meeting's recording so transcript lines can be checked by ear.
@MainActor
@Observable
final class MeetingAudioPlayer {
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private(set) var url: URL?
    private(set) var isPlaying = false
    private(set) var currentTime: TimeInterval = 0
    var duration: TimeInterval { player?.duration ?? 0 }

    func load(_ url: URL) {
        guard url != self.url else { return }
        stop()
        self.url = url
        player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
        currentTime = 0
    }

    func togglePlay() {
        guard let player else { return }
        if player.isPlaying { pause() } else { play() }
    }

    func play(from time: TimeInterval? = nil) {
        guard let player else { return }
        if let time { player.currentTime = max(0, time) }
        player.play()
        isPlaying = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        timer?.invalidate()
    }

    func stop() {
        pause()
        player = nil
        url = nil
        currentTime = 0
    }

    private func tick() {
        guard let player else { return }
        currentTime = player.currentTime
        if !player.isPlaying { pause() }
    }
}
