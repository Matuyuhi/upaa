import AppKit
import XCTest
@testable import UpaaKit

/// The button on the line of a diff under the pointer.
@MainActor
final class DiffRowsTests: XCTestCase {
    private let lines = [
        DiffLine(text: "a.swift", file: "a.swift", line: nil), DiffLine(text: "@@ -1,2 +1,2 @@", file: "a.swift", line: 1),
        DiffLine(text: " one", file: "a.swift", line: 1), DiffLine(text: "-two", file: "a.swift", line: 2),
        DiffLine(text: "+2", file: "a.swift", line: 2), DiffLine(text: "", file: "a.swift", line: 3),
        DiffLine(text: "\\ No newline at end of file", file: "a.swift", line: 4),
    ]
    private let inFile = 2...5
    private var window: NSWindow!
    private var rows: DiffRows!
    private var asked: [DiffLine] = []

    override func setUp() async throws {
        rows = DiffRows(width: 300, isVoiceOverOn: { false })
        rows.show(lines)
        rows.onAsk = { [unowned self] in self.asked.append($0) }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless,
                          backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = rows
        window.layoutIfNeeded()
    }

    override func tearDown() async throws { window.close() }

    private func row(_ index: Int) throws -> DiffRow {
        try XCTUnwrap(rows.view(at: index) as? DiffRow, "\(index)")
    }

    private func movePointer(to row: Int) throws {
        let frame = try self.row(row).frame
        rows.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: rows.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)))
    }

    /// The button, nil while it does not show.
    private var button: NSButton? {
        rows.subviews.lazy.compactMap { $0 as? NSButton }.first { !$0.isHidden }
    }

    func testTheButtonIsOnTheLineUnderThePointerAndPassesThatLine() throws {
        rows.claude = .idle
        XCTAssertNil(button)
        for row in inFile {
            try movePointer(to: row)
            let button = try XCTUnwrap(button, "\(row)")
            XCTAssertEqual(button.frame.midY, try self.row(row).frame.midY, accuracy: 1)
            button.performClick(nil)
        }
        XCTAssertEqual(asked, Array(lines[inFile]))
        for row in lines.indices where !inFile.contains(row) {
            try movePointer(to: row)
            XCTAssertNil(button, String(lines[row].text))
        }
    }

    func testThereIsAButtonOnlyWithAClaudeCodeAndItIsOffWhileThatWaits() throws {
        try movePointer(to: inFile.lowerBound)
        XCTAssertNil(button)
        // The pointer stays where it is.
        let states: [(claude: ClaudeStatus?, isOn: Bool?)] = [(.working, true), (.asking, false), (.idle, true), (nil, nil)]
        for (claude, isOn) in states {
            rows.claude = claude
            XCTAssertEqual(button?.isEnabled, isOn, "\(String(describing: claude))")
        }
    }

    func testVoiceOverHasTheButtonAsAnActionOfEachLine() throws {
        func actions() throws -> [[NSAccessibilityCustomAction]] {
            try lines.indices.map { try row($0).label.accessibilityCustomActions() ?? [] }
        }
        XCTAssertTrue(try actions().allSatisfy(\.isEmpty))
        rows.claude = .idle
        XCTAssertEqual(try actions().map(\.count), lines.indices.map { inFile.contains($0) ? 1 : 0 })
        for action in try actions().joined() { _ = action.handler?() }
        XCTAssertEqual(asked, Array(lines[inFile]))
        rows.claude = .asking
        XCTAssertTrue(try actions().allSatisfy(\.isEmpty))
    }
    func testAChangedDiffKeepsTheRowsOfTheLinesThatStay() throws {
        rows.claude = .idle
        let before = try lines.indices.map(row)
        // A line more over the others, whose numbers go up, and one less.
        var new = lines.map { line in DiffLine(text: line.text, file: line.file, line: line.line.map { $0 + 1 }) }
        new.insert(DiffLine(text: "+zero", file: "a.swift", line: 1), at: 2)
        new.removeLast()
        rows.show(new)
        window.layoutIfNeeded()
        XCTAssertEqual(try new.indices.map { try row($0).label.stringValue }, ["a.swift", "@@ -1,2 +1,2 @@", "zero", "one", "two", "2", " "])
        XCTAssertTrue(try row(1) === before[1])
        XCTAssertTrue(try row(5) === before[4])

        XCTAssertNil(button)
        for row in 2...6 {
            try movePointer(to: row)
            let button = try XCTUnwrap(button, "\(row)")
            // The new row is not over the button.
            XCTAssertGreaterThan(try XCTUnwrap(rows.subviews.firstIndex(of: button)),
                                 try XCTUnwrap(rows.subviews.firstIndex(of: try self.row(row))))
            button.performClick(nil)
        }
        XCTAssertEqual(asked, Array(new[2...6]))
        // The same diff, as when only the other files change, leaves the button.
        rows.show(new)
        XCTAssertNotNil(button)
        rows.show([])
        XCTAssertNil(button)
    }

    /// The rows of the diff in a scroll view.
    private func scroll(_ lines: [DiffLine], width: CGFloat = 300, height: CGFloat = 200) -> NSScrollView {
        let stack = NSStackView(), scroll = Chrome.scroller(stack)
        stack.edgeInsets = NSEdgeInsets()
        rows = DiffRows(width: 0, isVoiceOverOn: { false })
        stack.addFullWidth(rows)
        rows.show(lines)
        window.contentView = scroll
        window.setContentSize(NSSize(width: width, height: height))
        window.layoutIfNeeded()
        return scroll
    }

    /// Making a row for each line held the window for half a second (#791).
    func testALongDiffHasTheRowsNearThoseInSightAndEachLineStillWorks() throws {
        let long = (1...400).map { DiffLine(text: "+line \($0)", file: "a.swift", line: $0) }
        let scroll = self.scroll(long)
        XCTAssertEqual(rows.frame.height, CGFloat(long.count) * DiffRow.lineHeight)
        rows.claude = .idle
        rows.onAsk = { [unowned self] in self.asked.append($0) }
        XCTAssertLessThan(rows.words.count, 100)
        XCTAssertNil(rows.view(at: 399))

        scroll.contentView.scroll(to: NSPoint(x: 0, y: rows.frame.height - 200))
        window.layoutIfNeeded()
        XCTAssertNil(rows.view(at: 0))
        for index in [390, 399] {
            try movePointer(to: index)
            try XCTUnwrap(button).performClick(nil)
            _ = try row(index).label.accessibilityCustomActions()?.first?.handler?()
        }
        XCTAssertEqual(asked, [long[390], long[390], long[399], long[399]])
    }

    func testEachRowIsAsHighAsItsTextAtEveryWidth() throws {
        let words = "let value = someFunction(with: argument, and: another) ?? fallback"
        let texts = ["+", " short", "+" + words, "-        " + words, "+\t\t" + words, "+" + String(repeating: " ", count: 60) + words,
                     "+日本語の長い行がパネルの幅で折り返すときも、最後まで読めること。", "+👩‍👩‍👧 " + words, "@@ -1,2 +1,2 @@ " + words,
                     "+" + String(repeating: "x", count: 200)]
        let lines = texts.map { DiffLine(text: Substring($0), file: "a", line: 1) }
            + [DiffLine(text: Substring("folder/" + words), file: "a", line: nil)]
        for width in [300, 341.5, 470] as [CGFloat] {
            // High enough for all of them.
            _ = scroll(lines, width: width, height: 800)
            for (index, line) in lines.enumerated() {
                let label = try row(index).label
                let text = try XCTUnwrap(label.cell).cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 10000))
                XCTAssertEqual(try row(index).frame.height, text.height, accuracy: 0.5, "\(width) \(line.text)")
            }
            XCTAssertGreaterThan(rows.places[2].height, DiffRow.lineHeight, "\(width)")
        }
    }
}
