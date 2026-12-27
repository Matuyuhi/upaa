import AppKit
import XCTest
@testable import UpaaKit

/// The list of past sessions while words are looked for in their conversations too (#701).
@MainActor
final class ListSheetConversationsTests: XCTestCase {
    private var window: NSWindow!
    private var folder: TranscriptFolder!
    private var opened: [Int]?

    override func setUp() async throws {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        folder = try TranscriptFolder()
        opened = nil
    }

    override func tearDown() async throws {
        window.close()
        folder.remove()
    }

    /// A list of sessions with these titles, in each of which these texts were said.
    private func makeList(_ sessions: [(title: String, said: [String])]) throws -> ListSheet {
        let transcripts = try sessions.enumerated().map { try folder.transcript("\($0)", $1.said) }
        let list = ListSheet(on: window, columns: ["Title", "Folder", "Last Used"], placeholder: "", onClose: {})
        list.fill(sessions.map { session in ListSheet.Row(text: session.title) { _ in NSTextField(labelWithString: session.title) } },
                  conversations: ConversationSearch(transcripts)) { [weak self] in self?.opened = $0 }
        return list
    }

    private func type(_ words: String, in list: ListSheet) {
        list.search.stringValue = words
        list.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    /// The first words that each line shows: a heading's name and count, a row's title, and with it what was found and how
    /// many more.
    private func lines(of list: ListSheet) throws -> [[String]] {
        list.table.layoutSubtreeIfNeeded()
        return try (0 ..< list.table.numberOfRows).map { row in
            if list.tableView(list.table, isGroupRow: row) {
                return try XCTUnwrap(list.tableView(list.table, viewFor: nil, row: row)).words.prefix(2).map { $0 }
            }
            let title = try XCTUnwrap(list.tableView(list.table, viewFor: list.table.tableColumns[0], row: row)).words
            return title + (try XCTUnwrap(list.tableView(list.table, rowViewForRow: row)).words.filter { !$0.isEmpty })
        }
    }

    private func waitForTheEnd(of list: ListSheet) {
        wait(for: "the end of the search") { !list.searching }
    }

    func testConversationsWithTheWordsComeBelowTheTitles() throws {
        let list = try makeList([("Blink", ["the cursor blinks", "cursor"]), ("Cursor shape", ["cursor"]), ("Docs", ["tidy"]), ("Colors", ["a Cursor"])])
        type("cursor", in: list)
        // The titles do not wait for the conversations.
        XCTAssertEqual(try lines(of: list).first, ["Titles and Folders", "1"])
        waitForTheEnd(of: list)
        XCTAssertEqual(try lines(of: list), [
            ["Titles and Folders", "1"], ["Cursor shape"],
            ["In Conversations", "2"], ["Blink", "the cursor blinks", "1 more"], ["Colors", "a Cursor"],
        ])
        list.openButton.performClick(nil)
        XCTAssertEqual(opened, [1])
    }

    func testWithNoWordsTheListIsAsBefore() throws {
        let list = try makeList([("a", ["cursor"]), ("b", ["cursor"])])
        XCTAssertEqual(try lines(of: list), [["a"], ["b"]])
        type("cursor", in: list)
        type("  ", in: list)
        XCTAssertFalse(list.searching)
        XCTAssertEqual(try lines(of: list), [["a"], ["b"]])
        XCTAssertEqual(list.table.selectedRow, 0)
    }

    func testTheRowChosenStaysWhileMoreAreFound() throws {
        let list = try makeList([("cursor a", []), ("cursor b", [])] + (0 ..< 50).map { ("\($0)", ["cursor"]) })
        type("cursor", in: list)
        list.table.selectRowIndexes([2], byExtendingSelection: false)
        waitForTheEnd(of: list)
        XCTAssertEqual(list.table.numberOfRows, 54)
        XCTAssertEqual(list.table.selectedRow, 2)
        XCTAssertEqual(list.said?.words, "cursor b, cursor b, cursor b")
        XCTAssertEqual(list.table.rows(in: list.table.visibleRect).location, 0)
    }

    func testWithNoTitleTheFirstConversationIsChosen() throws {
        let list = try makeList([("a", []), ("b", ["cursor"]), ("c", ["cursor"])])
        type("cursor", in: list)
        XCTAssertFalse(list.openButton.isEnabled)
        XCTAssertEqual(list.table.selectedRow, -1)
        waitForTheEnd(of: list)
        XCTAssertEqual(list.table.selectedRow, 1)
        XCTAssertEqual(list.said?.words, "b, b, b, cursor")
        list.openButton.performClick(nil)
        XCTAssertEqual(opened, [1])
    }

    func testNothingFoundIsSaidOnlyAtTheEnd() throws {
        let list = try makeList([("a", ["b"]), ("c", ["d"])])
        type("cursor", in: list)
        XCTAssertNotEqual(list.said?.words, "No Matches")
        XCTAssertTrue(list.nothing.isHidden)
        waitForTheEnd(of: list)
        XCTAssertEqual(list.said?.words, "No Matches")
        XCTAssertFalse(list.nothing.isHidden)
        XCTAssertEqual(list.table.numberOfRows, 0)
        type("a", in: list)
        XCTAssertTrue(list.nothing.isHidden)
    }

    /// From one part to the other and back, by Control-N and Control-P, which the arrow keys do by AppKit.
    func testTheHeadingsAreNotChosen() throws {
        let list = try makeList([("cursor", []), ("b", ["cursor"])])
        type("cursor", in: list)
        waitForTheEnd(of: list)
        for (selector, row) in [(#selector(NSResponder.moveUp(_:)), 1), (#selector(NSResponder.moveDown(_:)), 3),
                                (#selector(NSResponder.moveDown(_:)), 3), (#selector(NSResponder.moveUp(_:)), 1)] {
            XCTAssertTrue(list.table.moveSelection(for: selector))
            XCTAssertEqual(list.table.selectedRow, row)
        }
        for heading in [0, 2] { XCTAssertFalse(list.tableView(list.table, shouldSelectRow: heading)) }
    }
}
