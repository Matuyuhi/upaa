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
        rows = DiffRows(lines) { line in
            let row = NSView()
            row.addSubview(NSTextField(labelWithString: String(line.text)))
            row.heightAnchor.constraint(equalToConstant: ChangesPanel.diffLineHeight).isActive = true
            return row
        }
        rows.onAsk = { [unowned self] in self.asked.append($0) }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless,
                          backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = rows
        window.layoutIfNeeded()
    }

    override func tearDown() async throws { window.close() }

    private func movePointer(to row: Int) throws {
        let frame = rows.arrangedSubviews[row].frame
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
            XCTAssertEqual(button.frame.midY, rows.arrangedSubviews[row].frame.midY, accuracy: 1)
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

    func testVoiceOverHasTheButtonAsAnActionOfEachLine() {
        func actions() -> [[NSAccessibilityCustomAction]] {
            rows.arrangedSubviews.map { $0.subviews.first?.accessibilityCustomActions() ?? [] }
        }
        XCTAssertTrue(actions().allSatisfy(\.isEmpty))
        rows.claude = .idle
        XCTAssertEqual(actions().map(\.count), lines.indices.map { inFile.contains($0) ? 1 : 0 })
        for action in actions().joined() { _ = action.handler?() }
        XCTAssertEqual(asked, Array(lines[inFile]))
        rows.claude = .asking
        XCTAssertTrue(actions().allSatisfy(\.isEmpty))
    }
    func testAChangedDiffKeepsTheRowsOfTheLinesThatStay() throws {
        rows.claude = .idle
        let before = rows.arrangedSubviews
        // A line more over the others, whose numbers go up, and one less.
        var new = lines.map { line in DiffLine(text: line.text, file: line.file, line: line.line.map { $0 + 1 }) }
        new.insert(DiffLine(text: "+zero", file: "a.swift", line: 1), at: 2)
        new.removeLast()
        rows.show(new)
        window.layoutIfNeeded()
        XCTAssertEqual(rows.arrangedSubviews.map { $0.words.first }, new.map { String($0.text) })
        XCTAssertTrue(rows.arrangedSubviews[1] === before[1])
        XCTAssertTrue(rows.arrangedSubviews[5] === before[4])

        XCTAssertNil(button)
        for row in 2...6 {
            try movePointer(to: row)
            let button = try XCTUnwrap(button, "\(row)")
            // The new row is not over the button.
            XCTAssertGreaterThan(try XCTUnwrap(rows.subviews.firstIndex(of: button)),
                                 try XCTUnwrap(rows.subviews.firstIndex(of: rows.arrangedSubviews[row])))
            button.performClick(nil)
        }
        XCTAssertEqual(asked, Array(new[2...6]))
        // The same diff, as when only the other files change, leaves the button.
        rows.show(new)
        XCTAssertNotNil(button)
        rows.show([])
        XCTAssertNil(button)
    }
}
