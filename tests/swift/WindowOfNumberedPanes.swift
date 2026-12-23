import AppKit
import Metal
import XCTest
@testable import UpaaKit

/// A window of upaa, not on screen until something in it asks a question, whose panes run /bin/sh and have the numbers of the
/// order they were made in.
@MainActor
final class WindowOfNumberedPanes {
    let window: NSWindow
    private(set) var tabs: TabbedWindow!
    private var panes: [TerminalView] = []
    /// The folder each pane was asked to start in.
    private(set) var folders: [String?] = []
    /// How many panes it has made when the next cannot start, as with no terminals left on the Mac.
    var most = Int.max
    /// What the user was told each time that a pane could not open.
    private(set) var failures: [String] = []
    let closed: ClosedTabs
    private let cache: RenderCache
    private let script: String
    var config: Config

    /// Its first tab is in the folder. By default nothing of Claude Code's is read, so that no test reads the user's own. The
    /// panes run script, which first prints ready.
    init(config text: String = "claude = false", in folder: String? = nil, script: String = "printf ready; read _") throws {
        let config = Config(text: text)
        self.config = config
        self.script = script
        // AppKit's own code expects the app to be there.
        _ = NSApplication.shared
        // The shaders are in the app, which scripts/test.sh builds before it runs these tests.
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = try XCTUnwrap(Bundle(url: checkout.appendingPathComponent("build/upaa.app")), "build upaa.app first")
        cache = try RenderCache(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()), fontName: config.fontFamily,
                                fontSize: config.fontSize, scale: 1, shaders: app)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        // With 0 days, closed tabs are only kept in memory.
        closed = ClosedTabs(days: 0, folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                            openElsewhere: [])
        let first = try makePane(in: folder, below: [])
        tabs = TabbedWindow(window: window, first: first, config: { [weak self] in self?.config ?? config }, closed: closed) { [weak self] folder, screen in
            guard let self else { throw StartFailure.other }
            return try makePane(in: folder, below: screen)
        }
        tabs.onStartFailure = { [weak self] title, error in self?.failures.append("\(title): \(error)") }
    }

    private func makePane(in folder: String?, below screen: [UInt8]) throws -> TerminalView {
        guard panes.count < most else { throw StartFailure.noTerminals }
        let renderer = try XCTUnwrap(Renderer(cache: cache))
        let session = try TerminalSession(cols: 80, rows: 24, command: script, cwd: folder, screen: screen)
        XCTAssertTrue(session.waitForText("ready"))
        let pane = TerminalView(session: session, renderer: renderer)
        panes.append(pane)
        folders.append(folder)
        return pane
    }

    subscript(number: Int) -> TerminalView { panes[number - 1] }

    /// The panes by their numbers, such as "1+2* 3": the tabs apart, a tab's panes from left to right and top to bottom,
    /// and * after the one that has the keyboard, which is in the tab that shows.
    var order: String {
        var order: [[String]] = []
        for entry in tabs.panes {
            if entry.tab == order.count { order.append([]) }
            let number = panes.firstIndex { $0 === entry.pane }.map { "\($0 + 1)" } ?? "?"
            order[entry.tab].append(number + (window.firstResponder === entry.pane ? "*" : ""))
        }
        return order.map { $0.joined(separator: "+") }.joined(separator: " ")
    }

    /// The tab list's rows.
    var list: TabListTable {
        func table(in view: NSView) -> TabListTable? {
            view as? TabListTable ?? view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        return table(in: window.contentView!)!
    }

    /// Drags a row of the tab list to another's place.
    func drag(row: Int, to place: Int) {
        list.onMove?(row, place)
        list.onMoved?(place, place - row)
    }

    /// A menu item with the tag that tells its action which tab or edge.
    func item(_ tag: Int) -> NSMenuItem {
        let item = NSMenuItem()
        item.tag = tag
        return item
    }

    func item(_ edge: NSRectEdge) -> NSMenuItem { item(Int(edge.rawValue)) }
}
