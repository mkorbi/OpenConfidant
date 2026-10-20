import Foundation

/// Streams 16-bit mono PCM audio into a WAV file as it is captured, so a
/// recording lives on disk (memory stays flat however long it runs) and
/// survives a crash. The header's size fields start at zero and are patched in
/// `finish()`; `repairHeader(at:sampleRate:)` fixes files a crash left behind.
///
/// Not thread-safe: use from a single serial queue.
final class WAVWriter {
    static let headerSize = 44

    let url: URL
    let sampleRate: Int
    private let handle: FileHandle
    private(set) var framesWritten = 0

    var duration: TimeInterval { Double(framesWritten) / Double(sampleRate) }

    init(url: URL, sampleRate: Int) throws {
        self.url = url
        self.sampleRate = sampleRate
        let header = Self.header(sampleRate: sampleRate, dataBytes: 0)
        guard FileManager.default.createFile(atPath: url.path, contents: header) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        handle = try FileHandle(forWritingTo: url)
        _ = try handle.seekToEnd()
    }

    /// Append samples in -1...1, converted to 16-bit PCM.
    func append(_ samples: [Float]) throws {
        guard !samples.isEmpty else { return }
        let pcm = samples.map { Int16(max(-1, min(1, $0)) * Float(Int16.max)) }
        try pcm.withUnsafeBufferPointer { try handle.write(contentsOf: Data(buffer: $0)) }
        framesWritten += samples.count
    }

    /// Patch the header's size fields and close the file.
    func finish() throws {
        try Self.writeSizes(to: handle, dataBytes: framesWritten * 2)
        try handle.close()
    }

    /// Fix the header of a WAV file whose writer never finished (e.g. the app
    /// crashed mid-recording). Returns the recovered duration in seconds.
    @discardableResult
    static func repairHeader(at url: URL, sampleRate: Int) throws -> TimeInterval {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attributes[.size] as? NSNumber)?.intValue ?? 0
        let dataBytes = max(0, fileSize - headerSize) & ~1 // whole 16-bit frames only
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try writeSizes(to: handle, dataBytes: dataBytes)
        return Double(dataBytes / 2) / Double(sampleRate)
    }

    // MARK: Header

    private static func writeSizes(to handle: FileHandle, dataBytes: Int) throws {
        try handle.seek(toOffset: 4)
        try handle.write(contentsOf: le32(36 + dataBytes))
        try handle.seek(toOffset: 40)
        try handle.write(contentsOf: le32(dataBytes))
    }

    private static func header(sampleRate: Int, dataBytes: Int) -> Data {
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(le32(36 + dataBytes))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.append(le32(16))             // fmt chunk size
        data.append(le16(1))              // PCM
        data.append(le16(1))              // mono
        data.append(le32(sampleRate))
        data.append(le32(sampleRate * 2)) // byte rate
        data.append(le16(2))              // block align
        data.append(le16(16))             // bits per sample
        data.append(contentsOf: Array("data".utf8))
        data.append(le32(dataBytes))
        return data
    }

    private static func le32(_ value: Int) -> Data {
        withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).littleEndian) { Data($0) }
    }

    private static func le16(_ value: Int) -> Data {
        withUnsafeBytes(of: UInt16(truncatingIfNeeded: value).littleEndian) { Data($0) }
    }
}
