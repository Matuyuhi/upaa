import AppKit
import XCTest
@testable import UpaaKit

/// The button and the mark on the output of a pane's last command.
@MainActor
final class PaneOutputTests: XCTestCase {
    private var window: WindowOfNumberedPanes!
    private var pane: TerminalView { window[1] }

    /// Shows a pane where a command printed two lines, with a prompt after them.
    override func setUp() async throws {
        window = try WindowOfNumberedPanes(script: ReportedCommand.script(printing: "printf 'one\\ntwo\\n'"))
        window.window.contentView?.layoutSubtreeIfNeeded()
    }

    /// The middle of a row of the pane, from the output's first one.
    private func place(_ row: Int) throws -> NSPoint {
        let output = try XCTUnwrap(pane.session.output)
        let frame = pane.frame(ofRows: Int(output.top) + row, count: 1)
        return NSPoint(x: frame.midX, y: frame.midY)
    }

    private var showsButton: Bool { pane.output.button.superview != nil && !pane.output.button.isHidden }
    private var showsMark: Bool { pane.output.mark.superview != nil && !pane.output.mark.isHidden }
    private var buttonPlace: NSPoint { NSPoint(x: pane.output.button.frame.midX, y: pane.output.button.frame.midY) }

    func testTheButtonShowsWhileThePointerIsOnTheOutputAndTheMarkWhileItIsOnTheButton() throws {
        pane.output.claude = .working
        for (row, shows) in [(0, true), (1, true), (2, false), (-1, false)] {
            pane.output.follow(try place(row), on: pane)
            XCTAssertEqual(showsButton, shows, "row \(row)")
            XCTAssertFalse(showsMark)
        }
        pane.output.follow(try place(0), on: pane)
        pane.output.follow(buttonPlace, on: pane.output.button)
        XCTAssertTrue(showsButton && showsMark)
        XCTAssertEqual(pane.output.mark.frame.height, 2 * pane.frame(ofRows: 0, count: 1).height, accuracy: 0.5)
        pane.output.follow(nil, on: nil)
        XCTAssertFalse(showsButton || showsMark)
    }

    /// The find bar can be over the output's rows, and in a narrow pane over the button.
    func testTheButtonStaysAwayFromAndUnderTheFindBar() throws {
        // The window looks for a Claude Code again as the find bar takes the keyboard.
        pane.showFindBar(nil)
        pane.output.claude = .idle
        let bar = try XCTUnwrap(pane.findBar)
        pane.output.follow(try place(0), on: bar.field)
        XCTAssertFalse(showsButton)
        pane.output.follow(try place(0), on: pane)
        XCTAssertTrue(showsButton)
        let order = pane.subviews
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: pane.output.button)), try XCTUnwrap(order.firstIndex(of: bar)))
    }

    func testThereIsAButtonOnlyWithAClaudeCodeAndItIsOffWhileThatWaits() throws {
        let states: [(claude: ClaudeStatus?, isOn: Bool?)] = [(nil, nil), (.working, true), (.asking, false), (.idle, true)]
        for (claude, isOn) in states {
            pane.output.claude = claude
            pane.output.follow(try place(0), on: pane)
            XCTAssertEqual(showsButton ? button(in: pane.output.button)?.isEnabled : nil, isOn, "\(String(describing: claude))")
        }
    }

    private func button(in view: NSView) -> NSButton? { view.subviews.lazy.compactMap { $0 as? NSButton }.first }

    func testWithTheSettingOffNothingShows() throws {
        pane.output.claude = .idle
        pane.output.hasButton = false
        pane.output.follow(try place(0), on: pane)
        XCTAssertFalse(showsButton)
        pane.output.give(try XCTUnwrap(pane.output.last).output.id)
        XCTAssertFalse(showsMark)
    }

    func testWhatWentStaysMarkedUntilAClickOrTheNextCommand() throws {
        pane.output.claude = .idle
        let id = try XCTUnwrap(pane.output.last).output.id
        pane.output.give(id)
        XCTAssertTrue(showsMark)
        pane.output.unmark()
        XCTAssertFalse(showsMark)
        pane.output.give(id)
        XCTAssertTrue(showsMark)
        wait(for: "program") { pane.session.foreground != nil }
        ReportedCommand.startNext(in: pane)
        wait(for: "the mark gone") {
            pane.showLink()
            return !showsMark
        }
        XCTAssertNil(pane.output.last)
    }
}
