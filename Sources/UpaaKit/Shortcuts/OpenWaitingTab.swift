import AppIntents
import AppKit

/// Brings upaa forward with the tab where Claude Code waits for an answer.
struct OpenWaitingTab: AppIntent {
    static var title: LocalizedStringResource = "Open Waiting Tab"
    static var description = IntentDescription("Brings upaa forward with the tab where Claude Code waits for an answer.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let app = NSApp.delegate as? AppDelegate, app.show(where: { $0.claude == .asking }) else {
            throw ShortcutError.notWaiting
        }
        return .result()
    }
}
