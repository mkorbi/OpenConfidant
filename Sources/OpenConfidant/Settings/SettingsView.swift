import SwiftUI

/// Tabbed preferences window (opened via the menu bar's "Settings…").
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }

            EngineSettingsView()
                .tabItem { Label("Engines & Models", systemImage: "cpu") }

            ShortcutsSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }

            MicrophoneSettingsView()
                .tabItem { Label("Microphone", systemImage: "mic") }
        }
        .frame(width: 520, height: 400)
    }
}
