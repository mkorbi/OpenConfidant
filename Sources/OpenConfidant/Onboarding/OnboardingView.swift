import SwiftUI
import AppKit
import Combine

struct OnboardingView: View {
    let onFinish: () -> Void

    @State private var micGranted = false
    @State private var accessibilityTrusted = false
    @State private var launchAtLogin = false

    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 14) {
                    permissionCard(
                        index: 1,
                        symbol: "mic.fill",
                        title: "Microphone access",
                        detail: "Required to record your voice for transcription.",
                        granted: micGranted,
                        grantTitle: "Grant Access",
                        grant: requestMicrophone,
                        openSettings: Permissions.openMicrophoneSettings)

                    permissionCard(
                        index: 2,
                        symbol: "keyboard",
                        title: "Accessibility access",
                        detail: "Lets OpenConfidant listen for the global shortcut and paste transcripts into other apps. macOS may also list this under Input Monitoring.",
                        granted: accessibilityTrusted,
                        grantTitle: "Grant Access",
                        grant: { Permissions.ensureAccessibility(prompt: true) },
                        openSettings: Permissions.openAccessibilitySettings)

                    modelCard
                    optionsCard
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(width: 520, height: 600)
        .onAppear(perform: refresh)
        .onReceive(poll) { _ in refresh() }
    }

    // MARK: Sections

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text("Welcome to OpenConfidant")
                .font(.title2.bold())
            Text("On-device dictation with Whisper and Parakeet. Two quick permissions and you're set.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
    }

    private var modelCard: some View {
        card {
            HStack(alignment: .top, spacing: 14) {
                stepBadge(3, symbol: "cpu")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Download a model").fontWeight(.semibold)
                    Text("Open Settings → Engines & Models and download one (Whisper Base is a good start). The active model runs your dictation.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Settings…", action: openSettings)
                        .controlSize(.small)
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var optionsCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Launch OpenConfidant at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { LaunchAtLogin.setEnabled(launchAtLogin) }
                Divider()
                Label {
                    Text("Tip: hold **Right ⌥ (Option)** and speak, then release to transcribe. Change this in Settings → Shortcuts.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lightbulb").foregroundStyle(.yellow)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Get Started", action: onFinish)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
        }
        .padding(16)
    }

    // MARK: Building blocks

    private func permissionCard(
        index: Int,
        symbol: String,
        title: String,
        detail: String,
        granted: Bool,
        grantTitle: String,
        grant: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) -> some View {
        card {
            HStack(alignment: .top, spacing: 14) {
                stepBadge(index, symbol: symbol)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).fontWeight(.semibold)
                    Text(detail)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !granted {
                        HStack {
                            Button(grantTitle, action: grant).controlSize(.small)
                            Button("Open Settings…", action: openSettings).controlSize(.small)
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
                if granted {
                    Label("Granted", systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.green)
                        .font(.title3)
                }
            }
        }
    }

    private func stepBadge(_ index: Int, symbol: String) -> some View {
        ZStack {
            Circle().fill(Color.accentColor.opacity(0.15)).frame(width: 34, height: 34)
            Image(systemName: symbol).foregroundStyle(.tint)
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
    }

    // MARK: Actions

    private func requestMicrophone() {
        Task {
            _ = await Permissions.ensureMicrophone()
            refresh()
        }
    }

    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    private func refresh() {
        micGranted = Permissions.microphoneStatus == .authorized

        let trusted = Permissions.accessibilityTrusted
        if trusted && !accessibilityTrusted {
            // Just became trusted — activate the global shortcut listener now.
            NotificationCenter.default.post(name: .shortcutsShouldReactivate, object: nil)
        }
        accessibilityTrusted = trusted

        launchAtLogin = LaunchAtLogin.isEnabled
    }
}
