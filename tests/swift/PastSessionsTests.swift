import AppKit
import XCTest
@testable import UpaaKit

/// The past sessions of Claude Code's folder in their sheet, with those open in a tab (#734).
@MainActor
final class PastSessionsTests: XCTestCase {
    private var window: NSWindow!
    private var opened: [String] = []
    private let sessions = (1...3).map { "\($0)1111111-1111-4111-8111-111111111111" }

    override func setUp() async throws {
        _ = NSApplication.shared
        try ClaudeConfigFolder.empty()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        opened = []
        // The first is the newest.
        let project = ClaudeConfigFolder.url.appendingPathComponent("projects/-usr")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        for (age, session) in sessions.enumerated() {
            let url = project.appendingPathComponent("\(session).jsonl")
            try #"{"type":"user","cwd":"/usr","message":{"role":"user","content":"cursor"}}"#.appending("\n")
                .write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600 * Double(age + 1))], ofItemAtPath: url.path)
        }
    }

    override func tearDown() async throws {
        window.close()
        try ClaudeConfigFolder.remove()
    }

    private func type(_ words: String, in list: ListSheet) {
        list.search.stringValue = words
        list.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        wait(for: "the end of the search") { !list.searching }
    }

    func testThoseOpenInATabAreFoundWhereTheyAre() throws {
        let list = PastSessions.show(on: window, running: [sessions[0], sessions[1]], here: [sessions[0]],
                                     onOpen: { [weak self] in self?.opened.append($0.session) }, onClose: {})
        wait(for: "the sessions") { list.table.numberOfRows > 0 }
        // Without words, only what there is to open.
        XCTAssertEqual(list.table.numberOfRows, 1)
        XCTAssertEqual([list.openButton.title, list.hint.stringValue], ["Open", ""])

        type("cursor", in: list)
        XCTAssertEqual(list.table.numberOfRows, 4, "a heading and the three")
        let expected = [("Go to Tab", "In a tab of this window."), ("Go to Tab", "In a tab of another window."), ("Open", "")]
        for (row, (button, hint)) in zip(1..., expected) {
            list.table.selectRowIndexes([row], byExtendingSelection: false)
            XCTAssertEqual([list.openButton.title, list.hint.stringValue], [button, hint])
            let used = try XCTUnwrap(list.tableView(list.table, viewFor: list.table.tableColumns[2], row: row)).words
            XCTAssertEqual(used == ["Open Now"], !hint.isEmpty, "\(used)")
            XCTAssertEqual(list.said?.words.hasSuffix("Open Now, cursor, \(hint)"), !hint.isEmpty, list.said?.words ?? "")
        }
        list.table.selectRowIndexes([2], byExtendingSelection: false)
        list.openButton.performClick(nil)
        XCTAssertEqual(opened, [sessions[1]])
    }

    func testWithoutWordsAListWithAllOpenHasNone() {
        let list = PastSessions.show(on: window, running: Set(sessions), here: [], onOpen: { _ in }, onClose: {})
        wait(for: "the sessions") { list.said != nil }
        XCTAssertEqual(list.table.numberOfRows, 0)
        XCTAssertFalse(list.openButton.isEnabled)
        type("cursor", in: list)
        XCTAssertEqual(list.table.numberOfRows, 4)
        XCTAssertTrue(list.openButton.isEnabled)
    }
}
