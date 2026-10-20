import Foundation

/// Keeps the Mac from idle-sleeping while long work (recording, transcribing)
/// is in progress. Closing a laptop lid still sleeps the Mac — nothing an app
/// can do prevents that.
final class KeepAwake {
    private let reason: String
    private var token: NSObjectProtocol?

    init(reason: String) {
        self.reason = reason
    }

    func begin() {
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: reason)
    }

    func end() {
        guard let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
    }
}
