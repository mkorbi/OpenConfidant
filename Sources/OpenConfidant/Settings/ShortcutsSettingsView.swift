import SwiftUI
import AppKit
import CoreGraphics

struct ShortcutsSettingsView: View {
    @Environment(Preferences.self) private var preferences
    @Environment(RecordingController.self) private var controller

    @State private var isRecordingCombo = false
    @State private var comboMonitor: Any?

    var body: some View {
        @Bindable var prefs = preferences

        Form {
            Section {
                Picker("Trigger", selection: triggerKind) {
                    Text("Single modifier key").tag(HotKeyKind.modifier)
                    Text("Key combination").tag(HotKeyKind.combo)
                }
                .pickerStyle(.segmented)

                switch prefs.hotKey {
                case .modifier(let modifier):
                    Picker("Key", selection: modifierSelection(current: modifier)) {
                        ForEach(ModifierKey.allCases) { key in
                            Text(key.displayName).tag(key)
                        }
                    }
                case .combo:
                    LabeledContent("Shortcut") {
                        HStack(spacing: 8) {
                            Text(prefs.hotKey.displayString)
                                .font(.body.monospaced())
                                .foregroundStyle(isRecordingCombo ? .secondary : .primary)
                            Button(isRecordingCombo ? "Press keys…" : "Record") {
                                toggleComboRecording()
                            }
                            .controlSize(.small)
                        }
                    }
                }
            } header: {
                Text("Global shortcut")
            } footer: {
                Text("A single modifier works best with a key that has no default action (Right ⌥, Right ⌘, or Fn).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Recording mode") {
                Picker("Mode", selection: $prefs.recordingMode) {
                    ForEach(RecordingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
            }

            permissionSection
        }
        .formStyle(.grouped)
        .onChange(of: prefs.hotKey) { controller.applyHotKey() }
        .onDisappear { stopComboRecording() }
    }

    // MARK: Permission

    @ViewBuilder
    private var permissionSection: some View {
        Section("Permission") {
            if controller.shortcutsEnabled {
                Label("Global shortcut is active", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Global shortcut needs Accessibility access", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("OpenConfidant listens for your shortcut system-wide. Grant Accessibility (and Input Monitoring if macOS asks), then enable.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Enable…") { controller.enableShortcuts(prompt: true) }
                            .buttonStyle(.borderedProminent)
                        Button("Open System Settings…") { Permissions.openAccessibilitySettings() }
                    }
                }
            }
        }
    }

    // MARK: Bindings

    private var triggerKind: Binding<HotKeyKind> {
        Binding(
            get: { preferences.hotKey.kind },
            set: { newValue in
                switch newValue {
                case .modifier:
                    if preferences.hotKey.kind != .modifier {
                        preferences.hotKey = .modifier(.rightOption)
                    }
                case .combo:
                    if preferences.hotKey.kind != .combo {
                        // ⌃⌥ D as a sensible starting point.
                        preferences.hotKey = .combo(
                            keyCode: 2,
                            flags: CGEventFlags([.maskControl, .maskAlternate]).rawValue)
                    }
                }
            })
    }

    private func modifierSelection(current: ModifierKey) -> Binding<ModifierKey> {
        Binding(
            get: { current },
            set: { preferences.hotKey = .modifier($0) })
    }

    // MARK: Combo recording

    private func toggleComboRecording() {
        if isRecordingCombo { stopComboRecording() } else { startComboRecording() }
    }

    private func startComboRecording() {
        isRecordingCombo = true
        comboMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else { return event } // require a modifier for a combo
            preferences.hotKey = .combo(keyCode: event.keyCode, flags: Self.cgFlags(from: flags).rawValue)
            stopComboRecording()
            return nil // swallow the recording keystroke
        }
    }

    private func stopComboRecording() {
        if let comboMonitor {
            NSEvent.removeMonitor(comboMonitor)
            self.comboMonitor = nil
        }
        isRecordingCombo = false
    }

    private static func cgFlags(from flags: NSEvent.ModifierFlags) -> CGEventFlags {
        var cg = CGEventFlags()
        if flags.contains(.command) { cg.insert(.maskCommand) }
        if flags.contains(.option)  { cg.insert(.maskAlternate) }
        if flags.contains(.control) { cg.insert(.maskControl) }
        if flags.contains(.shift)   { cg.insert(.maskShift) }
        return cg
    }
}
