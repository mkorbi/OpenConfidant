import SwiftUI

struct ShortcutsSettingsView: View {
    @Environment(Preferences.self) private var preferences
    @Environment(RecordingController.self) private var controller

    var body: some View {
        @Bindable var prefs = preferences

        Form {
            Section {
                LabeledContent("Start / stop dictation") {
                    HStack(spacing: 8) {
                        ShortcutRecorderField(hotKey: $prefs.hotKey)
                        Menu {
                            ForEach(ModifierKey.allCases) { key in
                                Button(key.displayName) { prefs.hotKey = .modifier(key) }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Pick a single modifier key from a list")
                    }
                }
            } header: {
                Text("Shortcut")
            } footer: {
                Text("Click the field, then press a key combination (like ⌃⌥D) or tap a single modifier (like Right ⌥) — or use the ▾ menu. A modifier with no default action (Right ⌥, Right ⌘, Fn) works best.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("When I press the shortcut", selection: $prefs.recordingMode) {
                    ForEach(RecordingMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup)
            } header: {
                Text("Behavior")
            }

            permissionSection
        }
        .formStyle(.grouped)
        .onChange(of: prefs.hotKey) { controller.applyHotKey() }
    }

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
}
