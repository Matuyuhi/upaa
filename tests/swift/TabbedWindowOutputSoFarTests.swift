import AppKit
import XCTest
@testable import UpaaKit

/// What a command that still runs has printed so far (#809), on its way into a Claude Code in another pane of its tab.
@MainActor
final class TabbedWindowOutputSoFarTests: XCTestCase {
    private var window: WindowOfNumberedPanes!

    override func setUp() async throws { try ClaudeConfigFolder.empty() }

    override func tearDown() async throws { try ClaudeConfigFolder.remove() }

    /// Two panes side by side. The one with the number runs a Claude Code that is idle and has the keyboard if hasKeyboard, and
    /// the other a command that prints this and goes on.
    private func open(claude: Int, hasKeyboard: Bool = false, printing command: String) throws {
        window = try WindowOfNumberedPanes(config: "", script: ReportedCommand.script(printing: "echo ended", thenPrinting: command))
        window.tabs.splitRight(nil)
        try say("idle", claude)
        window.window.contentView?.layoutSubtreeIfNeeded()
        // Which a pane does by itself a little later.
        for number in 1...2 { window[number].fitGrid() }
        let other = window[3 - claude]
        wait(for: "program") { other.session.foreground != nil }
        ReportedCommand.startNext(in: other)
        wait(for: "output so far") { other.output.soFar != nil }
        window.window.makeFirstResponder(hasKeyboard ? window[claude] : other)
        window.tabs.readClaude()
        window.tabs.refresh()
    }

    /// What the Claude Code in the pane is doing.
    private func say(_ status: String, _ number: Int) throws {
        let session = window[number].session
        wait(for: "program in pane \(number)") { session.foreground != nil }
        try ClaudeConfigFolder.write(#"{"status":"\#(status)"}"#, for: XCTUnwrap(session.foreground))
    }

    private func isMarked(_ number: Int) -> Bool {
        let mark = window[number].output.mark
        return mark.superview != nil && !mark.isHidden
    }

    func testWhatACommandHasPrintedGoesWhileItRuns() throws {
        for hasKeyboard in [false, true] {
            try open(claude: 2, hasKeyboard: hasKeyboard, printing: "echo serving")
            XCTAssertTrue(window.tabs.askItem.isOn)
            window.tabs.askClaudeAboutOutput(nil)
            XCTAssertEqual(window.order, "1+2*")
            XCTAssertTrue(window[2].session.waitForText("^[[200~`ls` (still running): ^[[201~^[[200~serving\n^[[201~"),
                          window[2].session.plainText())
            XCTAssertFalse(isMarked(1), "the rows move on")
            XCTAssertNotNil(window[1].output.soFar, "it was stopped")
        }
    }

    /// The rows would move away under the pointer.
    func testTheButtonDoesNotShowWhileACommandRuns() throws {
        try open(claude: 2, printing: "echo serving")
        let pane = window[1]
        pane.output.claude = .idle
        let row = pane.frame(ofRows: Int(try XCTUnwrap(pane.output.soFar).output.top), count: 1)
        pane.output.follow(NSPoint(x: row.midX, y: row.midY), on: pane)
        XCTAssertNil(pane.output.button.superview)
    }

    func testWhatTheBoxShowsGoesThoughMoreWasPrintedSince() throws {
        try open(claude: 2, printing: "seq 1 300; read _; echo more")
        defer { window.window.orderOut(nil) }
        window.tabs.askClaudeAboutOutput(nil)
        let box = try XCTUnwrap(window[1].output.box)
        window[1].session.write("\n")
        XCTAssertTrue(window[1].session.waitForText("more"))
        window[1].showLink()
        XCTAssertTrue(window[1].output.box === box, "the box went")
        try box.button(String(localized: "Give")).performClick(nil)
        XCTAssertTrue(window[2].session.waitForText("299\n300\n^[[201~"), window[2].session.plainText())
    }

    /// Its conversation is what the command that runs there has printed.
    func testAClaudeCodeIsNotGivenToAnother() throws {
        try open(claude: 1, hasKeyboard: true, printing: "echo conversation; cat")
        XCTAssertEqual(window.tabs.outputs(beside: window[1]), [window[2]])
        try say("idle", 2)
        window.tabs.readClaude()
        XCTAssertEqual(window.tabs.outputs(beside: window[1]), [])
        XCTAssertFalse(window.tabs.askItem.isOn)
    }
}
