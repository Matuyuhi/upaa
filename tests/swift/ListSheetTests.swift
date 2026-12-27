import AppKit
import XCTest
@testable import UpaaKit

/// Narrowing and choosing rows in the sheet of the past sessions and the closed tabs.
@MainActor
final class ListSheetTests: XCTestCase {
    private var window: NSWindow!
    private var opened: [Int]?
    private var closes = 0

    override func setUp() async throws {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        opened = nil
        closes = 0
    }

    override func tearDown() async throws {
        window.close()
    }

    /// A list with these rows; several is for one of which more than one can open.
    private func makeList(_ rows: [String], several: Bool) -> ListSheet {
        let list = ListSheet(on: window, columns: ["Name"], placeholder: "", openTitle: several ? { "Open \($0)" } : nil,
                             onClose: { [weak self] in self?.closes += 1 })
        list.fill(rows.map { row in ListSheet.Row(text: row) { _ in NSTextField(labelWithString: row) } }) { [weak self] in
            self?.opened = $0
        }
        return list
    }

    private func type(_ words: String, in list: ListSheet) {
        list.search.stringValue = words
        list.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    private func pressCommandA() throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
                                                   context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false,
                                                   keyCode: 0))
        XCTAssertTrue(try XCTUnwrap(window.attachedSheet).performKeyEquivalent(with: event))
    }

    /// Presses a key in the search field, which asks the list first: false when the list leaves it to the field.
    private func press(_ key: NSEvent.SpecialKey, code: UInt16, in list: ListSheet) throws -> Bool {
        let character = String(key.unicodeScalar)
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: 0,
                                                   context: nil, characters: character, charactersIgnoringModifiers: character,
                                                   isARepeat: false, keyCode: code))
        // Taken from the queue, it is the app's current event.
        NSApp.postEvent(event, atStart: true)
        _ = NSApp.nextEvent(matching: .keyDown, until: nil, inMode: .default, dequeue: true)
        return list.control(list.search, textView: NSTextView(), doCommandBy: #selector(NSResponder.scrollPageDown(_:)))
    }

    func testTheRowsWithEveryWordTypedStay() {
        let list = makeList(["fix the diff ~/upaa", "Diff ~/web", "zsh ~/upaa"], several: false)
        for (words, count, first) in [("", 3, 0), ("diff", 2, 0), ("UPAA diff", 1, 0), ("upaa  zsh ", 1, 2), ("web", 1, 1)] {
            type(words, in: list)
            XCTAssertEqual(list.numberOfRows(in: list.table), count, words)
            list.openButton.performClick(nil)
            XCTAssertEqual(opened, [first], words)
        }
        opened = nil
        type("nothing", in: list)
        XCTAssertFalse(list.openButton.isEnabled)
    }

    /// Also after a click on a row (#549, #564).
    func testTheSearchFieldKeepsTheKeyboard() throws {
        for several in [true, false] {
            let list = makeList(["a", "b"], several: several)
            let sheet = try XCTUnwrap(window.attachedSheet)
            XCTAssertIdentical(sheet.initialFirstResponder, list.search)
            XCTAssertFalse(list.table.acceptsFirstResponder, several ? "several open" : "one opens")
            window.endSheet(sheet)
        }
    }

    /// They would do nothing once the list does not take the keyboard (#564).
    func testTheKeysThatMoveThroughAListWorkFromTheSearchField() throws {
        // Each key, its code, and whether it leaves the list below its top. The scrolling may be animated.
        let keys: [(NSEvent.SpecialKey, UInt16, Bool)] = [(.pageDown, 121, true), (.pageUp, 116, false), (.end, 119, true), (.home, 115, false)]
        for several in [true, false] {
            let list = makeList((0 ..< 100).map(String.init), several: several)
            let sheet = try XCTUnwrap(window.attachedSheet)
            sheet.layoutIfNeeded()
            let view = try XCTUnwrap(list.table.enclosingScrollView?.contentView)
            let top = view.bounds.minY
            for (key, code, below) in keys {
                XCTAssertTrue(try press(key, code: code, in: list))
                wait(for: "scrolling by key \(code), several: \(several)", limit: 5) { (view.bounds.minY > top) == below }
            }
            XCTAssertTrue(try press(.downArrow, code: 125, in: list))
            XCTAssertEqual(list.table.selectedRow, 1)
            window.endSheet(sheet)
        }
    }

    /// By Control-N, which moves nothing at the last row.
    func testTheRowChosenComesIntoViewAtTheEndToo() throws {
        let list = makeList((0 ..< 100).map(String.init), several: false)
        try XCTUnwrap(window.attachedSheet).layoutIfNeeded()
        list.table.selectRowIndexes([99], byExtendingSelection: false)
        XCTAssertFalse(list.table.rows(in: list.table.visibleRect).contains(99))
        XCTAssertTrue(list.table.moveSelection(for: #selector(NSResponder.moveDown(_:))))
        XCTAssertEqual(list.table.selectedRow, 99)
        wait(for: "the last row", limit: 5) { list.table.rows(in: list.table.visibleRect).contains(99) }
    }

    func testTheRowsChosenOpenTogether() {
        let list = makeList(["a", "b", "c", "d", "e"], several: true)
        XCTAssertEqual(list.openButton.title, "Open 1", "the first is chosen, for Return and as a range's start")
        list.table.selectRowIndexes([0, 1, 3], byExtendingSelection: false)
        XCTAssertEqual(list.openButton.title, "Open 3")
        list.openButton.performClick(nil)
        XCTAssertEqual(opened, [0, 1, 3])
        XCTAssertEqual(closes, 1)
        XCTAssertNil(window.attachedSheet)
    }

    func testWithNoneChosenNoneOpens() {
        let list = makeList(["a", "b"], several: true)
        list.table.deselectAll(nil)
        XCTAssertEqual(list.openButton.title, "Open 0")
        XCTAssertFalse(list.openButton.isEnabled)
    }

    /// Also while the search field has the keyboard.
    func testCommandAChoosesAllThatTheWordsLeave() throws {
        let list = makeList(["a upaa", "b web", "c upaa"], several: true)
        type("upaa", in: list)
        try pressCommandA()
        list.openButton.performClick(nil)
        XCTAssertEqual(opened, [0, 2])
    }

    func testVoiceOverHearsWhatIsChosen() {
        let list = makeList(["a upaa", "b web", "c upaa"], several: true)
        XCTAssertEqual(list.said?.words, "a upaa")
        list.table.selectAll(nil)
        XCTAssertEqual(list.said?.words.hasSuffix(", Open 3"), true)
        for (words, said) in [("web", "b web"), ("nothing", "No Matches"), ("c", "c upaa")] {
            type(words, in: list)
            XCTAssertEqual(list.said?.words, said, words)
        }
        list.table.deselectAll(nil)
        XCTAssertEqual(list.said?.words, "Nothing Selected")
        type("nothing", in: list)
        XCTAssertEqual(list.said?.words, "No Matches")
    }

    /// Two closed shells in one folder read the same, and moving from one to the other is still said.
    func testVoiceOverHearsOfAnotherRowWithTheSameWords() {
        let list = makeList(["zsh", "zsh"], several: true)
        for row in [1, 0] {
            list.table.selectRowIndexes([row], byExtendingSelection: false)
            XCTAssertEqual(list.said?.rows, [row])
            XCTAssertEqual(list.said?.words, "zsh")
        }
    }

    func testAListToOpenOneTakesOne() {
        let list = makeList(["a", "b"], several: false)
        list.table.selectAll(nil)
        XCTAssertEqual(list.table.selectedRowIndexes, [0])
    }
}
