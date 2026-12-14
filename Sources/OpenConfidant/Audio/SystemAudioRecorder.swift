import Foundation
import AVFoundation
import CoreAudio
import AudioToolbox

/// Records what the Mac plays — the other people on a call — into a 16 kHz
/// mono WAV file, using a Core Audio process tap (macOS 14.2+).
///
/// A global tap captures the mixed output of every app except this one, so
/// OpenConfidant's own sounds and meeting playback aren't recorded. The tap
/// is read through a private aggregate device clocked by the current output
/// device; if the output device changes mid-meeting (headphones plugged in,
/// AirPods connected), the aggregate is rebuilt and recording continues.
///
/// The first use triggers macOS's "System Audio Recording" permission prompt.
/// If it's denied, the tap delivers silence.
///
/// Use from the main thread.
final class SystemAudioRecorder {
    enum RecorderError: LocalizedError {
        case tap(OSStatus)
        case noOutputDevice
        case aggregate(OSStatus)
        case format
        case start(OSStatus)
        case fileCreation(String)

        var errorDescription: String? {
            switch self {
            case .tap(let s):          return "Couldn't tap system audio (error \(s))."
            case .noOutputDevice:      return "No audio output device is available."
            case .aggregate(let s):    return "Couldn't set up system-audio capture (error \(s))."
            case .format:              return "System audio has an unsupported format."
            case .start(let s):        return "Couldn't start system-audio capture (error \(s))."
            case .fileCreation(let m): return "Couldn't create the system-audio file: \(m)"
            }
        }
    }

    private static let outputFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: AudioRecorder.sampleRate, channels: 1, interleaved: false)!

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var tapUID = ""
    private var tapFormat: AVAudioFormat?
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var outputListener: AudioObjectPropertyListenerBlock?
    private(set) var isRunning = false

    // The IO block runs on this queue; conversion state lives here.
    private let ioQueue = DispatchQueue(label: "io.koerbaecher.OpenConfidant.system-audio-io", qos: .userInitiated)
    private var converter: AVAudioConverter? // ioQueue only
    /// When recording was asked to start; the tap takes ~1 s to deliver its
    /// first audio, and that gap is filled with silence so this track lines
    /// up with the microphone's.
    private var requestedStart = Date()
    private var receivedFirstBuffer = false // ioQueue only

    private let writeQueue = DispatchQueue(label: "io.koerbaecher.OpenConfidant.system-audio-writer")
    private var writer: WAVWriter?   // writeQueue only
    private var writeError: String?  // writeQueue only

    /// Peak level (0...1) on the main queue.
    var onLevel: ((Float) -> Void)?

    func start(fileURL: URL) throws {
        if isRunning { stop() }

        let newWriter: WAVWriter
        do {
            newWriter = try WAVWriter(url: fileURL, sampleRate: Int(AudioRecorder.sampleRate))
        } catch {
            throw RecorderError.fileCreation(error.localizedDescription)
        }
        writeQueue.sync {
            writer = newWriter
            writeError = nil
        }
        requestedStart = Date()
        ioQueue.sync { receivedFirstBuffer = false }

        do {
            try createTap()
            try startAggregate()
        } catch {
            tearDown()
            writeQueue.sync {
                try? writer?.finish()
                writer = nil
            }
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
        isRunning = true
        observeOutputDevice()
    }

    @discardableResult
    func stop() -> RecordingResult? {
        guard isRunning else { return nil }
        isRunning = false
        stopObservingOutputDevice()
        tearDown()
        ioQueue.sync {} // let the last IO block finish
        return writeQueue.sync {
            guard let writer else { return nil }
            defer { self.writer = nil }
            do { try writer.finish() } catch { writeError = writeError ?? error.localizedDescription }
            return RecordingResult(url: writer.url, duration: writer.duration, writeError: writeError)
        }
    }

    // MARK: Tap

    private func createTap() throws {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: Self.ownProcessObject().map { [$0] } ?? [])
        description.uuid = UUID()
        description.name = "OpenConfidant meeting capture"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var id = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &id)
        guard status == noErr else { throw RecorderError.tap(status) }
        tapID = id
        tapUID = description.uuid.uuidString

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &asbd) == noErr,
              let format = AVAudioFormat(streamDescription: &asbd) else { throw RecorderError.format }
        tapFormat = format
    }

    // MARK: Aggregate device

    private func startAggregate() throws {
        guard let outputID = CoreAudioDevices.defaultOutputDeviceID(),
              let outputUID = CoreAudioDevices.uid(outputID) else { throw RecorderError.noOutputDevice }

        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "OpenConfidant System Audio",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUID]],
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        var status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr else { throw RecorderError.aggregate(status) }
        aggregateID = id

        guard let format = tapFormat else { throw RecorderError.format }
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, ioQueue) { [weak self] _, input, _, _, _ in
            self?.process(input, format: format)
        }
        guard status == noErr else { throw RecorderError.aggregate(status) }

        status = AudioDeviceStart(aggregateID, ioProcID)
        guard status == noErr else { throw RecorderError.start(status) }
    }

    private func stopAggregate() {
        guard aggregateID != kAudioObjectUnknown else { return }
        if let ioProcID {
            AudioDeviceStop(aggregateID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
        }
        ioProcID = nil
        AudioHardwareDestroyAggregateDevice(aggregateID)
        aggregateID = AudioObjectID(kAudioObjectUnknown)
    }

    private func tearDown() {
        stopAggregate()
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    // MARK: Output device changes

    private static var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private func observeOutputDevice() {
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.outputDeviceChanged()
        }
        outputListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, .main, listener)
    }

    private func stopObservingOutputDevice() {
        guard let outputListener else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutputAddress, .main, outputListener)
        self.outputListener = nil
    }

    /// Rebuild the aggregate on the new output device; the tap stays.
    private func outputDeviceChanged() {
        guard isRunning else { return }
        stopAggregate()
        try? startAggregate()
    }

    // MARK: IO (ioQueue)

    private func process(_ input: UnsafePointer<AudioBufferList>, format: AVAudioFormat) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input, deallocator: nil),
              buffer.frameLength > 0 else { return }
        if converter?.inputFormat != format {
            converter = AVAudioConverter(from: format, to: Self.outputFormat)
        }
        guard let converter else { return }

        let ratio = Self.outputFormat.sampleRate / format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.outputFormat, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = output.floatChannelData, output.frameLength > 0 else { return }
        var samples = Array(UnsafeBufferPointer(start: channel[0], count: Int(output.frameLength)))
        if !receivedFirstBuffer {
            receivedFirstBuffer = true
            let gap = Date().timeIntervalSince(requestedStart) - Double(samples.count) / AudioRecorder.sampleRate
            if gap > 0.02 {
                samples = [Float](repeating: 0, count: Int(gap * AudioRecorder.sampleRate)) + samples
            }
        }

        writeQueue.async { [weak self] in
            guard let self, let writer = self.writer, self.writeError == nil else { return }
            do { try writer.append(samples) } catch { self.writeError = error.localizedDescription }
        }
        if let onLevel {
            let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
            DispatchQueue.main.async { onLevel(min(peak, 1)) }
        }
    }

    // MARK: Helpers

    /// This app's Core Audio process object, to exclude it from the tap.
    private static func ownProcessObject() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address,
            UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }
}
