import AppKit
import CoreAudio
import SwiftUI

/// Notices when a call app (Zoom, Teams, Webex, a browser call…) starts using
/// the microphone and offers to record the meeting; offers to stop when the
/// call ends. Uses Core Audio's per-process "is using input" flag, so no
/// extra permission is needed.
@MainActor
final class CallDetector {
    struct Call: Equatable {
        let appName: String
        let bundleID: String
    }

    /// Bundle ID prefixes of apps whose mic use usually means a call.
    /// Prefixes also match their helper processes (e.g. `com.google.Chrome.helper`).
    static let callApps: [(prefix: String, name: String)] = [
        ("us.zoom.", "Zoom"),
        ("com.microsoft.teams", "Microsoft Teams"),
        ("com.cisco.webex", "Webex"),
        ("Cisco-Systems.Spark", "Webex"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("com.apple.FaceTime", "FaceTime"),
        ("com.hnc.Discord", "Discord"),
        ("com.skype.", "Skype"),
        ("com.google.Chrome", "Google Chrome"),
        ("com.microsoft.edgemac", "Microsoft Edge"),
        ("company.thebrowser.", "Arc"),
        ("org.mozilla.firefox", "Firefox"),
        ("com.brave.Browser", "Brave"),
        ("com.apple.WebKit.GPU", "Safari"),
        ("com.apple.Safari", "Safari"),
    ]

    static func appName(forBundleID bundleID: String) -> String? {
        callApps.first { bundleID.hasPrefix($0.prefix) }?.name
    }

    private let preferences: Preferences
    private let isRecording: () -> Bool
    private let isRecordingMeeting: () -> Bool
    private let startMeeting: () -> Void
    private let stopMeeting: () -> Void

    private var timer: Timer?
    private var currentCall: Call?
    /// Polls in a row without a call, so a short gap (mute, device switch)
    /// isn't taken as the end of the call.
    private var missedPolls = 0
    /// The call was going on while a meeting recorded: offer to stop when it ends.
    private var callDuringMeeting = false
    private let panel = CallPromptPanel()

    init(preferences: Preferences,
         isRecording: @escaping () -> Bool,
         isRecordingMeeting: @escaping () -> Bool,
         startMeeting: @escaping () -> Void,
         stopMeeting: @escaping () -> Void) {
        self.preferences = preferences
        self.isRecording = isRecording
        self.isRecordingMeeting = isRecordingMeeting
        self.startMeeting = startMeeting
        self.stopMeeting = stopMeeting
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        guard preferences.offerToRecordCalls else {
            currentCall = nil
            panel.close()
            return
        }
        let call = Self.activeCall()
        if let call {
            missedPolls = 0
            if isRecordingMeeting() { callDuringMeeting = true }
            if currentCall == nil, !isRecording() {
                panel.show(
                    title: "\(call.appName) is using your microphone",
                    message: "Record this meeting? Let everyone know you're recording.",
                    primary: "Record Meeting", secondary: "Not Now",
                    onPrimary: { [weak self] in self?.startMeeting() })
            }
            currentCall = call
        } else if currentCall != nil {
            missedPolls += 1
            guard missedPolls >= 3 else { return } // ~9 s without the mic
            let ended = currentCall!
            currentCall = nil
            panel.close()
            if callDuringMeeting, isRecordingMeeting() {
                panel.show(
                    title: "\(ended.appName) stopped using the microphone",
                    message: "The call seems to have ended. Stop recording the meeting?",
                    primary: "Stop Meeting", secondary: "Keep Recording",
                    onPrimary: { [weak self] in self?.stopMeeting() })
            }
            callDuringMeeting = false
        }
    }

    // MARK: Core Audio

    /// The first call app (other than us) currently capturing audio input.
    static func activeCall() -> Call? {
        let ownPID = getpid()
        for process in processObjects() where isRunningInput(process) && pid(process) != ownPID {
            guard let bundleID = bundleID(process), let name = appName(forBundleID: bundleID) else { continue }
            return Call(appName: name, bundleID: bundleID)
        }
        return nil
    }

    private static func processObjects() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func isRunningInput(_ process: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningInput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func pid(_ process: AudioObjectID) -> pid_t {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: pid_t = -1
        var size = UInt32(MemoryLayout<pid_t>.size)
        _ = AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value)
        return value
    }

    private static func bundleID(_ process: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr,
              let string = value?.takeRetainedValue() as String?, !string.isEmpty else { return nil }
        return string
    }
}

/// A small floating prompt in the top-right corner that doesn't take focus
/// away from the call. Closes itself after 45 seconds.
@MainActor
final class CallPromptPanel {
    private var panel: NSPanel?
    private var closeTimer: Timer?

    func show(title: String, message: String, primary: String, secondary: String, onPrimary: @escaping () -> Void) {
        close()
        let content = CallPromptView(
            title: title, message: message, primary: primary, secondary: secondary,
            onPrimary: { [weak self] in self?.close(); onPrimary() },
            onSecondary: { [weak self] in self?.close() })
        let hosting = NSHostingView(rootView: content)
        let size = hosting.fittingSize
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentView = hosting
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 12))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        closeTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    func close() {
        closeTimer?.invalidate()
        closeTimer = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct CallPromptView: View {
    let title: String
    let message: String
    let primary: String
    let secondary: String
    let onPrimary: () -> Void
    let onSecondary: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person.2.wave.2.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(message).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button(secondary, action: onSecondary)
                Button(primary, action: onPrimary)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
