import Foundation
import FluidAudio

/// Isolated FluidAudio (Parakeet) model surface — mapping the app's string model
/// keys to FluidAudio's `AsrModelVersion`, and exposing install/download/remove.
enum ParakeetModelStore {
    static func version(from raw: String) -> AsrModelVersion {
        switch raw {
        case "v2":         return .v2
        case "tdtCtc110m": return .tdtCtc110m
        case "tdtJa":      return .tdtJa
        default:           return .v3
        }
    }

    static func isInstalled(_ versionRaw: String) -> Bool {
        let version = version(from: versionRaw)
        return AsrModels.modelsExist(at: AsrModels.defaultCacheDirectory(for: version), version: version)
    }

    @discardableResult
    static func download(_ versionRaw: String) async throws -> URL {
        try await AsrModels.download(version: version(from: versionRaw))
    }

    static func remove(_ versionRaw: String) {
        let version = version(from: versionRaw)
        try? FileManager.default.removeItem(at: AsrModels.defaultCacheDirectory(for: version))
    }
}
