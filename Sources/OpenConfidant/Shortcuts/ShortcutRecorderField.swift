import SwiftUI
import AppKit
import CoreGraphics

/// A click-to-record control that captures either a key combination (modifiers +
/// a key, e.g. ⌃⌥D) or a single modifier tap (e.g. Right ⌥), auto-detecting
/// which. While recording it swallows the keystrokes so they don't leak to the
/// app; Esc cancels.
struct ShortcutRecorderField: View {
    @Binding var hotKey: HotKey

    @State private var isRecording = false
    @State private var monitor: Any?
    @State private var pendingModifier: ModifierKey?
    @State private var sawKeyDown = false

    var body: some View {
        Button(action: toggle) {
            Text(isRecording ? "Press a shortcut…  (Esc to cancel)" : hotKey.displayString)
                .font(.body.monospaced())
                .frame(minWidth: 170)
                .foregroundStyle(isRecording ? .secondary : .primary)
        }
        .buttonStyle(.bordered)
        .onDisappear(perform: stop)
    }

    private func toggle() { isRecording ? stop() : start() }

    private func start() {
        isRecording = true
        pendingModifier = nil
        sawKeyDown = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            process(event)
            return nil // swallow while recording
        }
    }

    private func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
        pendingModifier = nil
        sawKeyDown = false
    }

    private func process(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            if event.keyCode == 53 { stop(); return } // Esc cancels
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !mods.isEmpty else {
                sawKeyDown = true
                return // a combo needs a modifier; ignore bare keys
            }
            hotKey = .combo(keyCode: event.keyCode, flags: Self.cgFlags(mods).rawValue)
            stop()

        case .flagsChanged:
            guard let changed = ModifierKey.allCases.first(where: { $0.keyCode == Int64(event.keyCode) }) else { return }
            let isDown = event.modifierFlags.contains(Self.nsFlag(changed))
            let activeCount = Self.activeModifierCount(event.modifierFlags)
            if isDown {
                // Only a lone modifier is a candidate; multiple means a combo is being built.
                pendingModifier = (activeCount == 1) ? changed : nil
                sawKeyDown = false
            } else if pendingModifier == changed, activeCount == 0, !sawKeyDown {
                hotKey = .modifier(changed)
                stop()
            } else {
                pendingModifier = nil
            }

        default:
            break
        }
    }

    private static func activeModifierCount(_ flags: NSEvent.ModifierFlags) -> Int {
        let all: [NSEvent.ModifierFlags] = [.command, .option, .control, .shift, .function]
        return all.reduce(into: 0) { count, flag in
            if flags.contains(flag) { count += 1 }
        }
    }

    private static func nsFlag(_ key: ModifierKey) -> NSEvent.ModifierFlags {
        switch key {
        case .leftCommand, .rightCommand: return .command
        case .leftOption, .rightOption:   return .option
        case .leftControl, .rightControl: return .control
        case .fn:                         return .function
        }
    }

    private static func cgFlags(_ flags: NSEvent.ModifierFlags) -> CGEventFlags {
        var cg = CGEventFlags()
        if flags.contains(.command) { cg.insert(.maskCommand) }
        if flags.contains(.option)  { cg.insert(.maskAlternate) }
        if flags.contains(.control) { cg.insert(.maskControl) }
        if flags.contains(.shift)   { cg.insert(.maskShift) }
        return cg
    }
}
