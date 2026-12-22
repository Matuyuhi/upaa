import AppIntents
import AppKit

/// Brings upaa forward with the tab.
struct OpenTab: AppIntent {
    static var title: LocalizedStringResource = "Open Tab"
    static var description = IntentDescription("Brings upaa forward with the tab.")
    static var openAppWhenRun = true

    @Parameter(title: "Tab") var tab: PaneEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let app = NSApp.delegate as? AppDelegate, app.show(where: { Int($0.pane.session.pid) == tab.id }) else {
            throw ShortcutError.closed
        }
        return .result()
    }
}
