import Foundation
import CoreAudio

/// How a microphone connects — drives the icon/label in the picker.
enum MicrophoneKind {
    case builtIn
    case external      // USB / other wired
    case bluetooth
    case continuity    // iPhone / iPad via Apple Continuity
    case virtual       // aggregate / software devices
    case unknown

    init(transportType: UInt32) {
        switch transportType {
        case kAudioDeviceTransportTypeBuiltIn:
            self = .builtIn
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt,
             kAudioDeviceTransportTypeFireWire, kAudioDeviceTransportTypePCI:
            self = .external
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            self = .bluetooth
        case kAudioDeviceTransportTypeContinuityCaptureWired,
             kAudioDeviceTransportTypeContinuityCaptureWireless:
            self = .continuity
        case kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeVirtual:
            self = .virtual
        default:
            self = .unknown
        }
    }

    var symbol: String {
        switch self {
        case .builtIn:    return "laptopcomputer"
        case .external:   return "cable.connector"
        case .bluetooth:  return "dot.radiowaves.left.and.right"
        case .continuity: return "iphone"
        case .virtual:    return "waveform"
        case .unknown:    return "mic"
        }
    }

    var label: String {
        switch self {
        case .builtIn:    return "Built-in"
        case .external:   return "External"
        case .bluetooth:  return "Bluetooth"
        case .continuity: return "iPhone"
        case .virtual:    return "Virtual"
        case .unknown:    return "Microphone"
        }
    }
}

/// A selectable input device.
struct Microphone: Identifiable, Hashable {
    let deviceID: AudioDeviceID
    let uid: String
    let name: String
    let kind: MicrophoneKind

    var id: String { uid }

    static func == (lhs: Microphone, rhs: Microphone) -> Bool { lhs.uid == rhs.uid }
    func hash(into hasher: inout Hasher) { hasher.combine(uid) }
}
