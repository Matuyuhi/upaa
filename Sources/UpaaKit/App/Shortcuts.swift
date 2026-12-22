import AppIntents
import AppKit

// Actions of upaa for the Shortcuts app and Siri (#363). Each runs in upaa, which opens first when it is not running.
// Reading a pane and typing into it follow its tab's setting, as the upaa command does (RemoteControl).
// scripts/build-app.sh writes what macOS reads about them (Metadata.appintents) into the app.

/// What a pane's Claude Code is doing, for the Shortcuts app, and by its raw value in the last column of upaa list.
enum ClaudeState: String, AppEnum, CaseIterable {
    case idle, working, asking

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Claude Code"
    static var caseDisplayRepresentations: [ClaudeState: DisplayRepresentation] = [
        .idle: "Idle",
        .working: "Working",
        .asking: "Waiting",
    ]

    init(_ status: ClaudeStatus) {
        switch status {
        case .idle: self = .idle
        case .working: self = .working
        case .asking: self = .asking
        }
    }
}

/// A pane of upaa, named by its shell's process ID as the upaa command names it. A tab with one pane is one of these.
struct PaneEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tab"
    static var defaultQuery = PaneQuery()

    let id: Int
    @Property(title: "Name") var name: String
    @Property(title: "Folder") var folder: String
    @Property(title: "Claude Code") var claude: ClaudeState?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(folder)")
    }

    init(_ entry: TabbedWindow.PaneEntry) {
        id = Int(entry.pane.session.pid)
        folder = entry.directory ?? ""
        name = entry.pane.session.title ?? folder
        claude = entry.claude.map(ClaudeState.init)
    }

    /// The pane, while it is open.
    @MainActor
    var pane: (window: TabbedWindow, view: TerminalView)? {
        guard let app = NSApp.delegate as? AppDelegate else { return nil }
        for window in app.windows {
            if let entry = window.panes.first(where: { Int($0.pane.session.pid) == id }) { return (window, entry.pane) }
        }
        return nil
    }
}

struct PaneQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [Int]) async throws -> [PaneEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [PaneEntity] {
        ((NSApp.delegate as? AppDelegate)?.windows ?? []).flatMap(\.panes).map(PaneEntity.init)
    }
}

/// Why an action did not run, as the Shortcuts app and Siri say it.
enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case notWaiting, closed, noFolder, notStarted, busy, denied

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notWaiting: "Claude is not waiting in any tab."
        case .closed: "The tab is closed."
        case .noFolder: "Could not find where the folder is."
        case .notStarted: "Could not start a shell."
        case .busy: "The window is already asking something. Answer it, then try again."
        case .denied: "The tab did not allow this."
        }
    }
}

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

/// Every tab, with what its Claude Code is doing.
struct ListTabs: AppIntent {
    static var title: LocalizedStringResource = "List Tabs"
    static var description = IntentDescription("Gives upaa’s tabs, with their folders and what Claude Code is doing in them.")

    func perform() async throws -> some IntentResult & ReturnsValue<[PaneEntity]> {
        .result(value: try await PaneQuery().suggestedEntities())
    }
}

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

/// Types the text into the tab, as the upaa command's send does, once the tab allows it.
struct SendText: AppIntent {
    static var title: LocalizedStringResource = "Send Text to Tab"
    static var description = IntentDescription("Types text into a tab of upaa, if the tab allows it.")

    @Parameter(title: "Text") var text: String
    @Parameter(title: "Tab") var tab: PaneEntity
    @Parameter(title: "Press Return", default: true) var enter: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        let typed = enter ? text + TabbedWindow.enter : text
        let pane = try await allowed(tab, String(localized: "Allow typing into this pane?"), RemoteControl.visible(typed))
        if enter {
            // The next action must find Return pressed.
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                pane.session.submit(text) { done.resume() }
            }
        } else {
            pane.session.write(text)
        }
        return .result()
    }
}

/// The text on the tab's screen, as the upaa command's read gives it, once the tab allows it.
struct ReadScreen: AppIntent {
    static var title: LocalizedStringResource = "Read Tab’s Screen"
    static var description = IntentDescription("Gives the text on a tab’s screen in upaa, if the tab allows it.")

    @Parameter(title: "Tab") var tab: PaneEntity

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let pane = try await allowed(tab, String(localized: "Allow reading this pane’s screen?"))
        return .result(value: pane.session.plainText())
    }
}

/// The tab's pane once its tab allows the action, asked in a sheet as for the upaa command until the tab is set otherwise.
@MainActor
private func allowed(_ tab: PaneEntity, _ question: String, _ shown: String? = nil) async throws -> TerminalView {
    guard let found = tab.pane else { throw ShortcutError.closed }
    let (window, pane) = found
    var detail = String(localized: "Pane \(String(pane.session.pid)) in “\(pane.session.title ?? "upaa")”.") + "\n"
        + String(localized: "Asked by the Shortcuts app or Siri.")
    if let shown { detail += "\n\n" + shown }
    // When the Shortcuts app or Siri gives up (its time is up, or the user stops it), the sheet goes, as for a command
    // that went away, so a later Allow types or reads for no one.
    let sheet = Sheet()
    let answer = await withTaskCancellationHandler {
        await withCheckedContinuation { (done: CheckedContinuation<Bool?, Never>) in
            sheet.withdraw = window.allow(pane, question, detail: detail) { done.resume(returning: $0) }
        }
    } onCancel: {
        Task { @MainActor in sheet.withdraw?() }
    }
    guard let answer else { throw ShortcutError.busy }
    guard answer else { throw ShortcutError.denied }
    guard window.contains(pane) else { throw ShortcutError.closed }
    return pane
}

/// What takes down the sheet that asks, while it shows.
private final class Sheet: @unchecked Sendable {
    /// Used on the main thread only.
    var withdraw: (() -> Void)?
}

/// The phrases Siri knows the actions by. They also show in the Shortcuts app without a shortcut made first.
struct UpaaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenWaitingTab(), phrases: ["Open the waiting tab in \(.applicationName)"])
        AppShortcut(intent: NewTab(), phrases: ["Open a new tab in \(.applicationName)"])
        AppShortcut(intent: OpenTab(), phrases: ["Open a tab in \(.applicationName)"])
        AppShortcut(intent: SendText(), phrases: ["Send text to a tab in \(.applicationName)"])
    }
}
