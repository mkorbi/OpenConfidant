import Foundation
import AVFoundation
import CoreAudio
import AudioToolbox

/// A finished capture, saved on disk.
struct RecordingResult {
    let url: URL
    let duration: TimeInterval
    /// Set if some audio couldn't be written (e.g. the disk filled up).
    let writeError: String?
}

/// Captures microphone audio with `AVAudioEngine`, resamples it on the fly to the
/// 16 kHz mono stream Whisper expects, and streams it straight into a WAV file.
/// Memory stays flat however long the recording runs, and the audio survives a
/// crash (see ``RecordingStore/recoverLeftoverRecordings()``).
final class AudioRecorder {
    /// Target sample rate for the transcription engine.
    static let sampleRate: Double = 16_000

    enum RecorderError: LocalizedError {
        case noInputFormat
        case engineStart(String)
        case fileCreation(String)

        var errorDescription: String? {
            switch self {
            case .noInputFormat:       return "The selected microphone isn't providing audio."
            case .engineStart(let m):  return m
            case .fileCreation(let m): return "Couldn't create the recording file: \(m)"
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
    private var isRunning = false

    // Disk writes happen on a serial queue, off the realtime audio thread.
    private let writeQueue = DispatchQueue(label: "io.koerbaecher.OpenConfidant.recording-writer")
    private var writer: WAVWriter?   // writeQueue only
    private var writeError: String?  // writeQueue only

    /// Peak input level (0...1) delivered on the main queue for meters.
    var onLevel: ((Float) -> Void)?

    var running: Bool { isRunning }

    /// Start capturing from the given Core Audio device (nil = system default)
    /// into a new WAV file at `fileURL`.
    func start(deviceID: AudioDeviceID?, fileURL: URL) throws {
        if isRunning { stop() }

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

        let newWriter: WAVWriter
        do {
            newWriter = try WAVWriter(url: fileURL, sampleRate: Int(Self.sampleRate))
        } catch {
            throw RecorderError.fileCreation(error.localizedDescription)
        }
        writeQueue.sync {
            writer = newWriter
            writeError = nil
        }

        converter = AVAudioConverter(from: hwFormat, to: outputFormat)
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hwFormat) { [weak self] buffer, _ in
            self?.process(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            writeQueue.sync {
                try? writer?.finish()
                writer = nil
            }
            try? FileManager.default.removeItem(at: fileURL)
            throw RecorderError.engineStart(error.localizedDescription)
        }
        isRunning = true
    }

    /// Stop capturing, flush and finalize the file, and return it.
    @discardableResult
    func stop() -> RecordingResult? {
        guard isRunning else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false

        // Serial queue: this runs after every buffer already queued for writing.
        return writeQueue.sync {
            guard let writer else { return nil }
            defer { self.writer = nil }
            do {
                try writer.finish()
            } catch {
                writeError = writeError ?? error.localizedDescription
            }
            return RecordingResult(url: writer.url, duration: writer.duration, writeError: writeError)
        }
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

        let samples = Array(UnsafeBufferPointer(start: channel[0], count: Int(output.frameLength)))

        writeQueue.async { [weak self] in
            guard let self, let writer = self.writer, self.writeError == nil else { return }
            do {
                try writer.append(samples)
            } catch {
                self.writeError = error.localizedDescription
            }
        }

        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        if let onLevel {
            DispatchQueue.main.async { onLevel(min(peak, 1)) }
        }
    }
}
