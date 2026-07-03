import Foundation
import AVFoundation
import CoreAudio
import AudioToolbox

/// Captures microphone audio with `AVAudioEngine`, resampling on the fly to the
/// 16 kHz mono Float32 stream both Whisper and Parakeet expect.
final class AudioRecorder {
    /// Target sample rate for the transcription engines.
    static let sampleRate: Double = 16_000

    enum RecorderError: LocalizedError {
        case noInputFormat
        case engineStart(String)

        var errorDescription: String? {
            switch self {
            case .noInputFormat:      return "The selected microphone isn't providing audio."
            case .engineStart(let m): return m
            }
        }
    }

    private let engine = AVAudioEngine()
    private let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: AudioRecorder.sampleRate,
        channels: 1,
        interleaved: false)!

    private var converter: AVAudioConverter?
    private let lock = NSLock()
    private var samples: [Float] = []
    private var isRunning = false

    /// Peak input level (0...1) delivered on the main queue for meters.
    var onLevel: ((Float) -> Void)?

    var running: Bool { isRunning }

    /// Start capturing from the given Core Audio device (nil = system default).
    func start(deviceID: AudioDeviceID?) throws {
        if isRunning { _ = stop() }

        // Point AVAudioEngine's input at the chosen hardware device (macOS).
        if let deviceID, let unit = engine.inputNode.audioUnit {
            var device = deviceID
            AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &device,
                UInt32(MemoryLayout<AudioDeviceID>.size))
        }

        let inputNode = engine.inputNode
        let hwFormat = inputNode.inputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            throw RecorderError.noInputFormat
        }

        converter = AVAudioConverter(from: hwFormat, to: outputFormat)

        lock.withLock { samples.removeAll(keepingCapacity: true) }

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hwFormat) { [weak self] buffer, _ in
            self?.process(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            throw RecorderError.engineStart(error.localizedDescription)
        }
        isRunning = true
    }

    /// Stop capturing and return the accumulated 16 kHz mono samples.
    @discardableResult
    func stop() -> [Float] {
        guard isRunning else { return lock.withLock { samples } }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
        return lock.withLock { samples }
    }

    // MARK: Tap processing

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let converter, buffer.frameLength > 0 else { return }

        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        var fed = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }

        guard conversionError == nil,
              let channel = output.floatChannelData,
              output.frameLength > 0 else { return }

        let count = Int(output.frameLength)
        let pointer = channel[0]

        lock.withLock {
            samples.append(contentsOf: UnsafeBufferPointer(start: pointer, count: count))
        }

        var peak: Float = 0
        for i in 0..<count {
            let magnitude = abs(pointer[i])
            if magnitude > peak { peak = magnitude }
        }
        if let onLevel {
            DispatchQueue.main.async { onLevel(min(peak, 1)) }
        }
    }
}
