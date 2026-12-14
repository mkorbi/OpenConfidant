import SwiftUI

/// Tabbed preferences window (opened via the menu bar's "Settings…").
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }

            EngineSettingsView()
                .tabItem { Label("Model", systemImage: "cpu") }

            ShortcutsSettingsView()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }

            MicrophoneSettingsView()
                .tabItem { Label("Microphone", systemImage: "mic") }

            SummarySettingsView()
                .tabItem { Label("Summaries", systemImage: "text.badge.star") }
        }
        .frame(width: 540, height: 460)
    }
}
