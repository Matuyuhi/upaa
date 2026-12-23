import AppKit
import Metal
import XCTest
@testable import UpaaKit

/// TMP (#512): how long the app stands still while many closed tabs open. Not for main.
@MainActor
final class TmpManyTabsSpeedTests: XCTestCase {
    func testHowLongManyTabsTake() throws {
        _ = NSApplication.shared
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = try XCTUnwrap(Bundle(url: checkout.appendingPathComponent("build/upaa.app")))
        let config = Config(text: "claude = false")
        let cache = try RenderCache(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()), fontName: config.fontFamily,
                                    fontSize: config.fontSize, scale: 2, shaders: app)
        var making = 0.0
        func makePane(_ folder: String?, _ screen: [UInt8]) -> TerminalView? {
            let start = Date()
            defer { making += -start.timeIntervalSinceNow }
            guard let renderer = Renderer(cache: cache),
                  let session = TerminalSession(cols: 100, rows: 30, cwd: folder, screen: screen) else { return nil }
            return TerminalView(session: session, renderer: renderer)
        }
        let line = "\u{1b}[32msrc/main.swift\u{1b}[0m:\u{1b}[1m120\u{1b}[0m: a line of output of some length, as a build prints it\r\n"
        let screen = Array(String(repeating: line, count: 5000).utf8)
        for count in [1, 20, 50] {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let closed = ClosedTabs(days: 1, folder: folder)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.titled, .closable, .resizable],
                                  backing: .buffered, defer: false)
            let tabs = TabbedWindow(window: window, first: try XCTUnwrap(makePane(nil, [])), config: { config }, closed: closed) { makePane($0, $1) }
            window.orderFront(nil)
            for _ in 0..<count {
                let id = UUID()
                let pane = LastPane(session: nil, cwd: "/tmp", colors: TabColors(), window: 0, tab: id.uuidString, index: 0, places: [])
                closed.add(id: id, title: "t", index: 0, screens: [screen], panes: [pane], pane: pane)
            }
            making = 0
            let start = Date()
            tabs.reopenTabs(closed.take(Set(closed.tabs.map(\.id)), running: []))
            print("TMP-SPEED \(count) tabs of \(screen.count) bytes: \(-start.timeIntervalSinceNow) s, of which making the panes \(making) s")
            window.close()
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
