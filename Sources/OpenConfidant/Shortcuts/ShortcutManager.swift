import Foundation
import CoreGraphics

/// Listens for the configured global shortcut using a `CGEventTap`, emitting
/// press/release callbacks. An active tap (rather than listen-only) is used so
/// matched key *combinations* can be consumed; lone modifier keys are never
/// swallowed so they keep their normal behaviour.
///
/// Requires Accessibility (and possibly Input Monitoring) permission — until
/// granted, `start()` throws.
final class ShortcutManager {
    enum ShortcutError: LocalizedError {
        case tapCreationFailed
        var errorDescription: String? {
            "Couldn't start the global shortcut listener. Grant Accessibility access, then try again."
        }
    }

    /// Called when the shortcut goes down / up. Invoked on the main thread.
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?

    private var config: HotKey
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isHeld = false

    private static let comboMask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]

    init(config: HotKey) {
        self.config = config
    }

    var isRunning: Bool { eventTap != nil }

    func update(config: HotKey) {
        self.config = config
        isHeld = false
    }

    func start() throws {
        guard eventTap == nil else { return }

        let mask: CGEventMask =
            (CGEventMask(1) << CGEventType.keyDown.rawValue) |
            (CGEventMask(1) << CGEventType.keyUp.rawValue) |
            (CGEventMask(1) << CGEventType.flagsChanged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: shortcutEventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            throw ShortcutError.tapCreationFailed
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        eventTap = nil
        runLoopSource = nil
        isHeld = false
    }

    // Called from the C tap callback (on the main run loop).
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // The system disables taps that are slow or interrupted; re-enable.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        switch config {
        case .modifier(let modifier):
            if type == .flagsChanged,
               event.getIntegerValueField(.keyboardEventKeycode) == modifier.keyCode {
                let down = event.flags.contains(modifier.flagMask)
                if down, !isHeld {
                    isHeld = true
                    onPress?()
                } else if !down, isHeld {
                    isHeld = false
                    onRelease?()
                }
            }
            // Never consume a lone modifier — keep its normal function.
            return Unmanaged.passUnretained(event)

        case .combo(let keyCode, let flags):
            let wanted = CGEventFlags(rawValue: flags).intersection(Self.comboMask)
            let code = event.getIntegerValueField(.keyboardEventKeycode)

            if type == .keyDown,
               code == Int64(keyCode),
               event.flags.intersection(Self.comboMask) == wanted {
                if !isHeld {
                    isHeld = true
                    onPress?()
                }
                return nil // consume the combo
            }

            if type == .keyUp, code == Int64(keyCode), isHeld {
                isHeld = false
                onRelease?()
                return nil
            }

            return Unmanaged.passUnretained(event)
        }
    }
}

/// C-compatible tap callback; forwards to the manager stored in `userInfo`.
private let shortcutEventCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let manager = Unmanaged<ShortcutManager>.fromOpaque(userInfo).takeUnretainedValue()
    return manager.handle(type: type, event: event)
}
