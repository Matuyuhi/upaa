import AppIntents
import AppKit

/// Opens a tab in the front window, in the folder or else where the focused pane is, and starts Claude Code in it if
/// asked, as File > New Claude Tab does.
struct NewTab: AppIntent {
    static var title: LocalizedStringResource = "New Tab"
    static var description = IntentDescription("Opens a tab in upaa, in a folder, with Claude Code started in it if you like.")
    static var openAppWhenRun = true

    @Parameter(title: "Folder", supportedTypeIdentifiers: ["public.folder"])
    var folder: IntentFile?
    @Parameter(title: "Start Claude Code", default: false)
    var claude: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<PaneEntity> {
        guard let window = (NSApp.delegate as? AppDelegate)?.front else { throw ShortcutError.notStarted }
        NSApp.activate(ignoringOtherApps: true)
        let path = folder?.fileURL?.path
        if folder != nil, path == nil { throw ShortcutError.noFolder }
        let before = Set(window.panes.map { ObjectIdentifier($0.pane) })
        if claude {
            window.openClaudeTab(in: path)
        } else if let path {
            _ = window.openTab(in: path)
        } else {
            window.newTab(nil)
        }
        guard let entry = window.panes.first(where: { !before.contains(ObjectIdentifier($0.pane)) }) else {
            throw ShortcutError.notStarted
        }
        return .result(value: PaneEntity(entry))
    }
}
