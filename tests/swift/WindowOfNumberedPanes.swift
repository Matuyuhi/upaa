import AppKit
import Metal
import XCTest
@testable import UpaaKit

/// A window of upaa that is never on screen, whose panes run /bin/sh and have the numbers of the order they were made in.
@MainActor
final class WindowOfNumberedPanes {
    let window: NSWindow
    private(set) var tabs: TabbedWindow!
    private var panes: [TerminalView] = []
    /// The folder each pane was asked to start in.
    private(set) var folders: [String?] = []
    private let cache: RenderCache

    /// Its first tab is in the folder.
    init(in folder: String? = nil) throws {
        // AppKit's own code expects the app to be there.
        _ = NSApplication.shared
        // The shaders are in the app, which scripts/test.sh builds before it runs these tests.
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = try XCTUnwrap(Bundle(url: checkout.appendingPathComponent("build/upaa.app")), "build upaa.app first")
        let config = Config(text: "claude = false")
        cache = try RenderCache(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()), fontName: config.fontFamily,
                                fontSize: config.fontSize, scale: 1, shaders: app)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        let first = try XCTUnwrap(makePane(in: folder, below: []))
        // With 0 days, closed tabs are only kept in memory.
        let closed = ClosedTabs(days: 0, folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        tabs = TabbedWindow(window: window, first: first, config: { config }, closed: closed) { [weak self] folder, screen in
            self?.makePane(in: folder, below: screen)
        }
    }

    private func makePane(in folder: String?, below screen: [UInt8]) -> TerminalView? {
        guard let renderer = Renderer(cache: cache),
              let session = TerminalSession(cols: 80, rows: 24, command: "printf ready; read _", cwd: folder, screen: screen),
              session.waitForText("ready")
        else { return nil }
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

    /// Waits until the panes are in the order: what the window reads of their folders reaches it a little later.
    func wait(for order: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<500 where self.order != order { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(self.order, order, file: file, line: line)
    }

    /// A menu item with the tag that tells its action which tab or edge.
    func item(_ tag: Int) -> NSMenuItem {
        let item = NSMenuItem()
        item.tag = tag
        return item
    }

    func item(_ edge: NSRectEdge) -> NSMenuItem { item(Int(edge.rawValue)) }
}
