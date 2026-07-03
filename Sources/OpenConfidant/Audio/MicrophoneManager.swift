import Foundation
import Observation
import CoreAudio

/// Observable list of available microphones, kept in sync with hardware changes
/// (a mic being plugged in, an iPhone appearing via Continuity, etc.).
@MainActor
@Observable
final class MicrophoneManager {
    private(set) var microphones: [Microphone] = []
    private(set) var systemDefaultUID: String?

    init() {
        refresh()
        CoreAudioDevices.addChangeListener(on: .main) { [weak self] in
            self?.refresh()
        }
    }

    func refresh() {
        microphones = CoreAudioDevices.inputDeviceIDs().compactMap { device in
            guard let uid = CoreAudioDevices.uid(device) else { return nil }
            return Microphone(
                deviceID: device,
                uid: uid,
                name: CoreAudioDevices.name(device) ?? "Microphone",
                kind: MicrophoneKind(transportType: CoreAudioDevices.transportType(device)))
        }
        if let defaultID = CoreAudioDevices.defaultInputDeviceID() {
            systemDefaultUID = CoreAudioDevices.uid(defaultID)
        } else {
            systemDefaultUID = nil
        }
    }

    /// The microphone matching a stored UID, if still present.
    func microphone(uid: String?) -> Microphone? {
        guard let uid else { return nil }
        return microphones.first { $0.uid == uid }
    }

    /// Human-readable name for the current selection (nil UID = system default).
    func displayName(forSelectedUID uid: String?) -> String {
        if let mic = microphone(uid: uid) { return mic.name }
        if let def = microphone(uid: systemDefaultUID) { return "System Default (\(def.name))" }
        return "System Default"
    }

    /// Resolve the selection to a concrete device for capture, freshly, in case
    /// device IDs changed since enumeration. Falls back to the system default.
    func resolveDeviceID(uid: String?) -> AudioDeviceID? {
        if let uid, let device = CoreAudioDevices.deviceID(forUID: uid) { return device }
        return CoreAudioDevices.defaultInputDeviceID()
    }
}
