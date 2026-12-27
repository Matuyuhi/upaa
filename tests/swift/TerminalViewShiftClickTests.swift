import AppKit
import XCTest
@testable import UpaaKit

/// What a click with Shift held does to the selection (#699). Which end moves is in SessionExtendSelectionTests.zig.
@MainActor
final class TerminalViewShiftClickTests: XCTestCase {
    private static let text = "one two three four"
    /// When the next click comes, further from the last than those of a double click are apart.
    private var time: TimeInterval = 0

    /// A window whose pane shows the text.
    private func windowOfText(_ text: String = text, printing before: String = "") throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(script: "printf '\(before)\(text)\\nready'; read _")
        window.window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    private func pass() { time += NSEvent.doubleClickInterval * 2 }

    private func click(_ pane: TerminalView, _ click: MouseClick) {
        for number in 1...click.times {
            func event(at column: CGFloat) -> PointerEvent {
                PointerEvent(at: pane.place(column: column, row: click.row), modifiers: click.modifiers, clicks: number, time: time)
            }
            pane.mouseDown(with: event(at: click.from))
            if let to = click.to { pane.mouseDragged(with: event(at: to)) }
            pane.mouseUp(with: event(at: click.to ?? click.from))
        }
    }

    func testTheSelectionIsAsInATextViewOfMacOS() throws {
        let window = try windowOfText()
        let pane = window[1]
        let view = ClickedTextView(Self.text)
        func shift(_ from: CGFloat, to: CGFloat? = nil, times: Int = 1) -> MouseClick {
            MouseClick(from: from, to: to, modifiers: .shift, times: times)
        }
        let two = MouseClick(from: 4.1, to: 6.9), twoBackward = MouseClick(from: 6.9, to: 4.1)
        let twoAndThree = MouseClick(from: 4.1, to: 12.9), wordTwo = MouseClick(from: 5.4, times: 2)
        let cases: [[MouseClick]] = [
            // On either side, and on one after the other.
            [two, shift(12.9)], [two, shift(1.1)], [two, shift(12.9), shift(1.1)], [two, shift(1.1), shift(12.9)],
            [twoBackward, shift(12.9)], [twoBackward, shift(1.1)],
            // Inside.
            [twoAndThree, shift(6.1)], [twoAndThree, shift(10.9)],
            // As far from both ends.
            [MouseClick(from: 4.1, to: 5.9), shift(5.1)],
            // Dragging on, also past the end that stays.
            [two, shift(12.9, to: 17.9)], [two, shift(1.1, to: 12.9)],
            // By words.
            [wordTwo, shift(10.4)], [wordTwo, shift(1.4)], [wordTwo, shift(10.4), shift(1.4)],
            [wordTwo, shift(15.4), shift(9.4)], [wordTwo, shift(15.4), shift(1.4), shift(5.4)],
            // A double click with Shift.
            [two, shift(10.4, times: 2)],
            [MouseClick(from: 5.4, times: 3), shift(10.4)],
        ]
        for clicks in cases {
            view.deselect()
            for number in clicks.indices {
                pass()
                click(pane, clicks[number])
                try view.click(clicks[number], at: time)
                XCTAssertEqual(pane.session.selectionText(), view.selectedText, "after \(clicks[...number])")
            }
        }
        // After Select All, by characters again. The pane has another line below.
        pass()
        pane.selectAll(nil)
        click(pane, shift(5.1))
        view.selectAll()
        try view.click(shift(5.1), at: time)
        XCTAssertEqual(pane.session.selectionText()?.components(separatedBy: "\n").first, view.selectedText)
    }

    /// Near by characters, though not by cells, as the lines are short.
    func testTheNearerEndOverSeveralLinesIsThatOfATextView() throws {
        let text = "one two three four\nab\n日本 cd"
        let window = try windowOfText(text)
        let pane = window[1]
        let view = ClickedTextView(text)
        for (number, click) in [
            MouseClick(from: 8.1, to: 12.9), MouseClick(from: 20.9, row: 2, modifiers: .shift),
            MouseClick(from: 1.1, row: 1, modifiers: .shift), MouseClick(from: 17.1, modifiers: .shift),
        ].enumerated() {
            pass()
            self.click(pane, click)
            try view.click(click, at: time)
            XCTAssertEqual(pane.session.selectionText(), view.selectedText, "after click \(number + 1)")
        }
    }

    /// Without a selection, Shift changes nothing: a click selects nothing, and two and three a word and a line.
    func testWithoutASelectionItIsAClick() throws {
        let window = try windowOfText()
        let pane = window[1]
        let selected: [(times: Int, text: String?)] = [(1, nil), (2, "two"), (3, Self.text)]
        for (times, text) in selected {
            pass()
            click(pane, MouseClick(from: 5.4))
            pass()
            click(pane, MouseClick(from: 5.4, modifiers: .shift, times: times))
            XCTAssertEqual(pane.session.selectionText(), text)
        }
    }

    /// Over a program that asks for the mouse, Shift is how to start a selection.
    func testOverAProgramWithTheMouseItStartsAnew() throws {
        let window = try windowOfText(printing: "\\033[?1000h")
        let pane = window[1]
        let words: [(from: CGFloat, to: CGFloat, text: String)] = [(4.1, 6.9, "two"), (8.1, 12.9, "three")]
        for (from, to, text) in words {
            pass()
            click(pane, MouseClick(from: from, to: to, modifiers: .shift))
            XCTAssertEqual(pane.session.selectionText(), text)
        }
    }
}
