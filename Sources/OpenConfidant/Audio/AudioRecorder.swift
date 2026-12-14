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
///
/// Every recording gets a fresh `AVAudioEngine`. When the input hardware changes
/// mid-recording — most often a Bluetooth headset switching from its music
/// profile to its headset (mic) profile, which changes the sample rate and is
/// heard as a short glitch — Core Audio stops the engine. The recorder notices
/// (configuration-change notification plus a watchdog), builds a new engine
/// for the current hardware format, and keeps writing into the same file.
///
/// Use from the main thread.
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

    private static let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: AudioRecorder.sampleRate,
        channels: 1,
        interleaved: false)!

    private var engine: AVAudioEngine?
    private var configObserver: NSObjectProtocol?
    private var watchdog: Timer?
    private var requestedDeviceID: AudioDeviceID?
    private var isRunning = false
    private var isRestarting = false
    private var failedRestarts = 0
    /// Guards against a restart storm (each restart triggering another
    /// hardware change): after several restarts in a few seconds, pause
    /// briefly instead of switching the mic on and off continuously.
    private var recentRestarts: [Date] = []
    private var restartPausedUntil: Date?

    // Disk writes happen on a serial queue, off the realtime audio thread.
    private let writeQueue = DispatchQueue(label: "io.koerbaecher.OpenConfidant.recording-writer")
    private var writer: WAVWriter?   // writeQueue only
    private var writeError: String?  // writeQueue only

    /// Peak input level (0...1) delivered on the main queue for meters.
    var onLevel: ((Float) -> Void)?

    /// Called on the main queue when the input was lost and couldn't be
    /// recovered. Audio captured so far is still in the file; call `stop()`.
    var onInputLost: ((String) -> Void)?

    var running: Bool { isRunning }

    /// Start capturing from the given Core Audio device (nil = system default)
    /// into a new WAV file at `fileURL`.
    func start(deviceID: AudioDeviceID?, fileURL: URL) throws {
        if isRunning { stop() }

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

        requestedDeviceID = deviceID
        do {
            try startEngine()
        } catch {
            writeQueue.sync {
                try? writer?.finish()
                writer = nil
            }
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
        isRunning = true
        failedRestarts = 0
        recentRestarts = []
        restartPausedUntil = nil
        startWatchdog()
    }

    /// Stop capturing, flush and finalize the file, and return it.
    @discardableResult
    func stop() -> RecordingResult? {
        guard isRunning else { return nil }
        isRunning = false
        watchdog?.invalidate()
        watchdog = nil
        tearDownEngine()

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

    // MARK: Engine lifecycle

    private func startEngine() throws {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode

        // Point the engine's input at the chosen hardware device (macOS). If the
        // device is gone (headset switched off), fall back to the system default.
        if let deviceID = requestedDeviceID, let unit = inputNode.audioUnit {
            var device = deviceID
            let status = AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &device,
                UInt32(MemoryLayout<AudioDeviceID>.size))
            if status != noErr { requestedDeviceID = nil }
        }

        // Read the format only after the device is set, from this fresh engine,
        // so it matches what the hardware delivers right now.
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw RecorderError.noInputFormat
        }

        // Each tap owns its converter, so buffers from an old hardware format
        // never meet a converter built for a new one.
        var converter = AVAudioConverter(from: format, to: Self.outputFormat)
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            if converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: Self.outputFormat)
            }
            guard let converter else { return }
            self?.process(buffer, with: converter)
        }

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.restartAfterHardwareChange()
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            self.engine = engine
            tearDownEngine()
            throw RecorderError.engineStart(error.localizedDescription)
        }
        self.engine = engine
    }

    private func tearDownEngine() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
    }

    /// The hardware changed under us (sample rate, Bluetooth profile, device
    /// unplugged): rebuild the engine and keep recording into the same file.
    private func restartAfterHardwareChange() {
        guard isRunning, !isRestarting else { return }
        let now = Date()
        if let until = restartPausedUntil, now < until { return } // the watchdog retries afterwards
        recentRestarts = recentRestarts.filter { now.timeIntervalSince($0) < 3 } + [now]
        if recentRestarts.count > 3 {
            recentRestarts = []
            restartPausedUntil = now.addingTimeInterval(2)
            tearDownEngine()
            return
        }
        isRestarting = true
        tearDownEngine()
        do {
            try startEngine()
            isRestarting = false
            failedRestarts = 0
        } catch {
            isRestarting = false
            failedRestarts += 1
            // A Bluetooth profile switch can take a moment to settle; the
            // watchdog retries. Give up after ~5 seconds of trying.
            if failedRestarts >= 10 {
                onInputLost?("The microphone stopped delivering audio (\(error.localizedDescription)).")
            }
        }
    }

    /// Catches an engine that stopped without telling us, and retries restarts
    /// that failed while the hardware was still switching.
    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.isRunning, !self.isRestarting else { return }
            if self.engine?.isRunning != true {
                self.restartAfterHardwareChange()
            }
        }
    }

    // MARK: Tap processing (realtime audio thread)

    private func process(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) {
        guard buffer.frameLength > 0 else { return }

        let ratio = Self.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.outputFormat, frameCapacity: capacity) else { return }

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
