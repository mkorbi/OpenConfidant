import Foundation
import CoreGraphics

/// A single modifier key, distinguishing physical side (and Fn), used for
/// modifier-only shortcuts like "hold Right ⌥ to dictate".
enum ModifierKey: String, CaseIterable, Identifiable, Codable {
    case rightOption
    case rightCommand
    case fn
    case leftCommand
    case leftOption
    case leftControl
    case rightControl

    var id: String { rawValue }

    /// Virtual keycode reported by `flagsChanged` events for this physical key.
    var keyCode: Int64 {
        switch self {
        case .leftCommand:  return 55
        case .rightCommand: return 54
        case .leftOption:   return 58
        case .rightOption:  return 61
        case .leftControl:  return 59
        case .rightControl: return 62
        case .fn:           return 63
        }
    }

    /// The general flag mask set while this modifier is held.
    var flagMask: CGEventFlags {
        switch self {
        case .leftCommand, .rightCommand:  return .maskCommand
        case .leftOption, .rightOption:    return .maskAlternate
        case .leftControl, .rightControl:  return .maskControl
        case .fn:                          return .maskSecondaryFn
        }
    }

    var displayName: String {
        switch self {
        case .rightOption:  return "Right ⌥ (Option)"
        case .rightCommand: return "Right ⌘ (Command)"
        case .fn:           return "Fn (Globe)"
        case .leftCommand:  return "Left ⌘ (Command)"
        case .leftOption:   return "Left ⌥ (Option)"
        case .leftControl:  return "Left ⌃ (Control)"
        case .rightControl: return "Right ⌃ (Control)"
        }
    }
}

enum HotKeyKind: Hashable {
    case modifier
    case combo
}

/// The configured global shortcut: either a single modifier key or a
/// modifier+key combination.
enum HotKey: Codable, Equatable {
    case modifier(ModifierKey)
    case combo(keyCode: UInt16, flags: UInt64)

    var kind: HotKeyKind {
        switch self {
        case .modifier: return .modifier
        case .combo:    return .combo
        }
    }

    var displayString: String {
        switch self {
        case .modifier(let modifier):
            return modifier.displayName
        case .combo(let keyCode, let flags):
            return HotKey.comboString(keyCode: keyCode, flags: flags)
        }
    }

    static func comboString(keyCode: UInt16, flags: UInt64) -> String {
        let cg = CGEventFlags(rawValue: flags)
        var result = ""
        if cg.contains(.maskControl)   { result += "⌃" }
        if cg.contains(.maskAlternate) { result += "⌥" }
        if cg.contains(.maskShift)     { result += "⇧" }
        if cg.contains(.maskCommand)   { result += "⌘" }
        result += KeyCodeMap.name(for: keyCode)
        return result
    }
}

/// Minimal virtual-keycode → label map for displaying key combinations.
enum KeyCodeMap {
    static func name(for keyCode: UInt16) -> String {
        map[keyCode] ?? "Key \(keyCode)"
    }

    private static let map: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
        100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}
