import AppIntents
import AppKit

/// Brings upaa forward with the tab where Claude Code has waited longest for an answer.
struct OpenWaitingTab: AppIntent {
    static var title: LocalizedStringResource = "Open Waiting Tab"
    static var description = IntentDescription("Brings upaa forward with the tab where Claude Code waits for an answer.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let app = NSApp.delegate as? AppDelegate, let longest = app.waitingTabs.first else {
            throw ShortcutError.notWaiting
        }
        app.show { $0.pane.session.pid == longest.pane }
        return .result()
    }
}
