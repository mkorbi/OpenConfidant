import Foundation

/// Keeps the Mac from idle-sleeping while long work (recording, transcribing)
/// is in progress. Closing a laptop lid still sleeps the Mac — nothing an app
/// can do prevents that.
final class KeepAwake {
    private let reason: String
    private var token: NSObjectProtocol?
    private var holders = 0

    init(reason: String) {
        self.reason = reason
    }

    /// Calls nest: the Mac stays awake until every `begin()` has its `end()`
    /// (e.g. a new recording while the previous one is still transcribing).
    func begin() {
        holders += 1
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: reason)
    }

    func end() {
        holders = max(0, holders - 1)
        guard holders == 0, let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
    }
}
