import Foundation
import AVFoundation

/// Decodes an audio file of any AVFoundation-supported format into the 16 kHz
/// mono Float32 samples the engines expect. Runs synchronously — call it off the
/// main thread (the queue uses a detached task).
enum AudioFileLoader {
    enum LoadError: LocalizedError {
        case unreadable
        case conversionFailed

        var errorDescription: String? {
            switch self {
            case .unreadable:        return "Couldn't read this audio file."
            case .conversionFailed:  return "Couldn't convert this audio to the required format."
            }
        }
    }

    static func loadSamples(url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0,
              let inputBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount) else {
            throw LoadError.unreadable
        }
        try file.read(into: inputBuffer)

        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: AudioRecorder.sampleRate,
            channels: 1,
            interleaved: false),
              let converter = AVAudioConverter(from: sourceFormat, to: outputFormat) else {
            throw LoadError.conversionFailed
        }

        let ratio = outputFormat.sampleRate / sourceFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(frameCount) * ratio) + 4096
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else {
            throw LoadError.conversionFailed
        }

        var fed = false
        var conversionError: NSError?
        converter.convert(to: outputBuffer, error: &conversionError) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return inputBuffer
        }
        if let conversionError { throw conversionError }

        guard let channel = outputBuffer.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: channel[0], count: Int(outputBuffer.frameLength)))
    }

    static func isAudioFile(_ url: URL) -> Bool {
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType,
           type.conforms(to: .audio) {
            return true
        }
        let extensions: Set<String> = ["wav", "mp3", "m4a", "aiff", "aif", "caf", "flac", "aac", "mp4", "ogg", "opus", "wma"]
        return extensions.contains(url.pathExtension.lowercased())
    }
}
