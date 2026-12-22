import Foundation

/// Keeps the Mac from sleeping by itself while Claude Code works (claude-keep-awake, #373). The display still turns off,
/// and closing the lid still puts the Mac to sleep. macOS takes the hold back when upaa quits, also after a crash.
final class KeepAwake {
    /// Set while the Mac is held awake.
    private var activity: NSObjectProtocol?

    /// Holds the Mac awake while one of the Claude Codes works, and lets it sleep once none does.
    func follow(_ claudes: [ClaudeStatus]) {
        let working = claudes.contains(.working)
        guard working != (activity != nil) else { return }
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        } else {
            // The reason is what pmset -g assertions shows.
            activity = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Claude Code is working")
        }
    }
}
