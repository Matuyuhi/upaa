import AppKit
import XCTest
@testable import UpaaKit

/// What a pane printed on its way into a Claude Code in another pane of its tab.
@MainActor
final class TabbedWindowOutputTests: XCTestCase {
    private var window: WindowOfNumberedPanes!

    override func setUp() async throws { try ClaudeConfigFolder.empty() }

    override func tearDown() async throws { try ClaudeConfigFolder.remove() }

    /// Panes side by side, each after a command that printed something; those with these numbers run a Claude Code that is
    /// idle. The first has the keyboard.
    private func open(panes: Int, claudes: ClosedRange<Int>? = 2...2, printing command: String = "echo one", config: String = "",
                      marksPastes: Bool = true) throws {
        window = try WindowOfNumberedPanes(config: config, script: ReportedCommand.script(printing: command, marksPastes: marksPastes))
        for _ in 1..<panes { window.tabs.splitRight(nil) }
        if let claudes { for number in claudes { try say("idle", number) } }
        window.window.contentView?.layoutSubtreeIfNeeded()
        // Which a pane does by itself a little later.
        for number in 1...panes { window[number].fitGrid() }
        window.window.makeFirstResponder(window[1])
        window.tabs.readClaude()
        window.tabs.refresh()
    }

    /// What the Claude Code in the pane is doing.
    private func say(_ status: String, _ number: Int) throws {
        let session = window[number].session
        wait(for: "program in pane \(number)") { session.foreground != nil }
        try ClaudeConfigFolder.write(#"{"status":"\#(status)"}"#, for: XCTUnwrap(session.foreground))
    }

    private func screen(_ number: Int) -> String { window[number].session.plainText() }

    func testTheOutputGoesIntoTheClaudeCodeBesideThePaneAndTheKeyboardWithIt() throws {
        try open(panes: 2)
        XCTAssertEqual(window.order, "1*+2")
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertEqual(window.order, "1+2*")
        XCTAssertTrue(window[2].session.waitForText("^[[200~`zig build` (exit 1): ^[[201~^[[200~one\n^[[201~"), screen(2))
        XCTAssertFalse(screen(1).contains("(exit 1)"))
    }

    /// Each line break would be a Return there.
    func testNoLinesGoIntoAProgramThatDoesNotMarkPastes() throws {
        try open(panes: 2, marksPastes: false)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertTrue(window[2].session.waitForText("(exit 1)"))
        XCTAssertNil(window[1].output.mark.superview, "marked as if it went")
    }

    func testTheSelectedTextGoesInPlaceOfTheOutput() throws {
        try open(panes: 2)
        XCTAssertEqual(window.tabs.askItem.title, String(localized: "Ask Claude About Last Output"))
        window[1].selectAll(nil)
        XCTAssertEqual(window.tabs.askItem.title, String(localized: "Ask Claude About Selection"))
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertTrue(window[2].session.waitForText("^[[200~ one\n$ ready\n^[[201~"), screen(2))
    }

    func testNothingGoesIntoAnAnswer() throws {
        try open(panes: 2)
        // After the window read what Claude Code does last.
        try say("waiting", 2)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertEqual(window.order, "1*+2")
        XCTAssertFalse(window.tabs.askItem.isOn)
        try say("busy", 2)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertEqual(window.order, "1+2*")
        XCTAssertTrue(window[2].session.waitForText("(exit 1)"))
        XCTAssertEqual(screen(2).components(separatedBy: "(exit 1)").count, 2, "once")
    }

    func testTheMenuItemIsOnWithAnOutputAndAClaudeCodeInAnotherPane() throws {
        let cases: [(panes: Int, claudes: ClosedRange<Int>?, command: String, config: String, isOn: Bool)] = [
            (2, 2...2, "echo one", "", true), (2, nil, "echo one", "", false),
            (1, 1...1, "echo one", "", false), (2, 2...2, ":", "", false), (2, 2...2, "echo one", "claude = false", false),
            // From the Claude Code's own pane.
            (2, 1...1, "echo one", "", true), (2, 1...1, ":", "", false), (2, 1...1, "echo one", "claude = false", false),
            // The setting takes only the button away.
            (2, 2...2, "echo one", "claude-output-button = false", true),
        ]
        for entry in cases {
            try open(panes: entry.panes, claudes: entry.claudes, printing: entry.command, config: entry.config)
            XCTAssertEqual(window.tabs.askItem.isOn, entry.isOn, "\(entry)")
        }
    }

    func testAClaudeCodeWithTheKeyboardGetsTheOutputBesideIt() throws {
        // One that fills the tab hides the other pane, which shows again with what went marked.
        for isZoomed in [false, true] {
            try open(panes: 2, claudes: 1...1)
            if isZoomed { window.tabs.toggleZoom(nil) }
            window.tabs.askClaudeAboutOutput(nil)
            XCTAssertEqual(window.order, "1*+2")
            XCTAssertTrue(window[1].session.waitForText("^[[200~`zig build` (exit 1): ^[[201~^[[200~one\n^[[201~"), screen(1))
            XCTAssertFalse(screen(2).contains("(exit 1)"))
            XCTAssertNil(window.tabs.tabs[0].zoom)
            XCTAssertEqual(window[2].output.mark.superview != nil && !window[2].output.mark.isHidden, true, "\(isZoomed)")
        }
    }

    func testAClaudeCodeWithTheKeyboardThatWaitsForTheUserGetsNothing() throws {
        try open(panes: 2, claudes: 1...1)
        // After the window read what Claude Code does last.
        try say("waiting", 1)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertFalse(window.tabs.askItem.isOn)
        try say("idle", 1)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertTrue(window[1].session.waitForText("(exit 1)"))
        XCTAssertEqual(screen(1).components(separatedBy: "(exit 1)").count, 2, "once")
    }

    func testTextSelectedInAClaudeCodeDoesNotGoIntoItself() throws {
        try open(panes: 2, claudes: 1...1)
        window[1].selectAll(nil)
        XCTAssertFalse(window.tabs.askItem.isOn)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertEqual(window.order, "1*+2")
        XCTAssertNil(window[2].output.mark.superview, "the output went in its place")
    }

    func testOneOfSeveralOutputsIsPickedByItsPlaceAndCommand() throws {
        try open(panes: 3, claudes: 1...1)
        var picked: [TerminalView] = []
        let menu = window.tabs.menu(of: window.tabs.outputs(beside: window[1]), beside: window[1]) { picked.append($0) }
        XCTAssertEqual(menu.items.map(\.title), Array(repeating: String(localized: "Right: \("zig build")"), count: 2))
        XCTAssertEqual(menu.items.map(\.isEnabled), [true, true])
        XCTAssertEqual(menu.items.compactMap(\.image).count, 2)
        if #available(macOS 27, *) { XCTAssertTrue(menu.items.allSatisfy { $0.preferredImageVisibility == .visible }) }
        XCTAssertEqual(Set(menu.items.map { $0.accessibilityTitle() }).count, 2, "said the same")
        menu.performActionForItem(at: 1)
        XCTAssertEqual(picked, [window[3]])

        // A pane that runs a command has none, so the other's goes without a menu.
        func run(_ number: Int) {
            wait(for: "program") { window[number].session.foreground != nil }
            ReportedCommand.startNext(in: window[number])
            wait(for: "no output") { window[number].output.last == nil }
        }
        run(3)
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertTrue(window[1].session.waitForText("(exit 1)"))
        XCTAssertNotNil(window[2].output.mark.superview)
        run(2)
        XCTAssertFalse(window.tabs.askItem.isOn)
    }

    func testTheSettingTurnsTheButtonOffAndOnInAnOpenWindow() throws {
        try open(panes: 2)
        XCTAssertTrue(window[1].output.hasButton)
        for isOn in [false, true] {
            window.config = Config(text: "claude-output-button = \(isOn)")
            window.tabs.refresh()
            XCTAssertEqual(window[1].output.hasButton, isOn)
        }
    }

    func testOneOfSeveralClaudeCodesIsPickedByItsPlace() throws {
        try open(panes: 3, claudes: 1...3)
        window.window.makeFirstResponder(window[2])
        try say("waiting", 3)
        window.tabs.readClaude()
        var picked: [TerminalView] = []
        let title = "Claude Code"
        // A zoomed pane is where it was among the others.
        for isZoomed in [false, true] {
            if isZoomed { window.tabs.toggleZoom(nil) }
            let menu = window.tabs.menu(of: window.tabs.claudes(beside: window[2]), beside: window[2]) { picked.append($0) }
            XCTAssertEqual(menu.items.map(\.title), [String(localized: "Left: \(title)"), String(localized: "Right: \(title)")], "\(isZoomed)")
            XCTAssertEqual(menu.items.map(\.isEnabled), [true, false])
            XCTAssertEqual(menu.items.compactMap(\.image).count, 2)
            menu.performActionForItem(at: 0)
        }
        XCTAssertEqual(picked, [window[1], window[1]])
        XCTAssertEqual(window.tabs.claudeState(beside: window[2]), .idle, "one of them takes it")
    }

    func testALongOutputShowsInABoxBeforeItGoes() throws {
        try open(panes: 2, printing: "seq 1 300")
        defer { window.window.orderOut(nil) }
        func button(_ title: String) throws -> NSButton {
            try XCTUnwrap(window[1].output.box).button(title)
        }
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertTrue(window.window.firstResponder === window[1].output.box)
        try button(String(localized: "Don't Give")).performClick(nil)
        XCTAssertNil(window[1].output.box)
        XCTAssertEqual(window.order, "1*+2")

        window.tabs.askClaudeAboutOutput(nil)
        try button(String(localized: "Give")).performClick(nil)
        XCTAssertNil(window[1].output.box)
        XCTAssertEqual(window.order, "1+2*")
        XCTAssertTrue(window[2].session.waitForText("299\n300\n^[[201~"), screen(2))
    }

    func testTheKeyboardGoesBackToTheClaudeCodeThatTheBoxWasOpenedFrom() throws {
        try open(panes: 2, claudes: 1...1, printing: "seq 1 300")
        defer { window.window.orderOut(nil) }
        for title in [String(localized: "Don't Give"), String(localized: "Give")] {
            window.tabs.askClaudeAboutOutput(nil)
            let box = try XCTUnwrap(window[2].output.box)
            XCTAssertTrue(window.window.firstResponder === box)
            try box.button(title).performClick(nil)
            XCTAssertNil(window[2].output.box)
            XCTAssertEqual(window.order, "1*+2", title)
        }
        XCTAssertTrue(window[1].session.waitForText("299\n300\n^[[201~"), screen(1))
    }

    func testTheKeyboardDoesNotGoToAClaudeCodeThatIsHiddenSinceTheBoxOpened() throws {
        try open(panes: 2, claudes: 1...1, printing: "seq 1 300")
        defer { window.window.orderOut(nil) }
        window.tabs.askClaudeAboutOutput(nil)
        window.tabs.toggleZoom(nil)
        let box = try XCTUnwrap(window[2].output.box)
        window.window.makeFirstResponder(box)
        try box.button(String(localized: "Don't Give")).performClick(nil)
        XCTAssertEqual(window.order, "1+2*")
    }

    /// Nothing of it is in view (#815).
    func testTheOutputOfAFoldedPaneShowsInABoxOverTheClaudeCodeThatGetsIt() throws {
        try open(panes: 2, claudes: 1...1)
        defer { window.window.orderOut(nil) }
        // With the keyboard in the Claude Code, the other pane folds.
        window.tabs.toggleFold(nil)
        XCTAssertEqual(window.order, "1*+2")
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[2]])
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertNil(window[2].output.box)
        try XCTUnwrap(window[1].output.box).button(String(localized: "Give")).performClick(nil)
        XCTAssertTrue(window[1].session.waitForText("^[[200~`zig build` (exit 1): ^[[201~^[[200~one\n^[[201~"), screen(1))
        XCTAssertEqual(window.order, "1*+2")
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[2]], "it opened")
    }

    /// Where the output goes, the keyboard goes (#815).
    func testAFoldedClaudeCodeOpensAsItGetsAnOutput() throws {
        try open(panes: 2)
        window.tabs.fold([window[2]])
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertEqual(window.order, "1+2*")
        XCTAssertEqual(window.tabs.tabs[0].folded, [])
        XCTAssertTrue(window[2].session.waitForText("(exit 1)"))
    }

    func testTheBoxGoesWhenTheNextCommandStarts() throws {
        try open(panes: 2, printing: "seq 1 300")
        defer { window.window.orderOut(nil) }
        window.tabs.askClaudeAboutOutput(nil)
        XCTAssertNotNil(window[1].output.box)
        wait(for: "program") { window[1].session.foreground != nil }
        ReportedCommand.startNext(in: window[1])
        wait(for: "the box gone") {
            window[1].showLink()
            return window[1].output.box == nil
        }
        XCTAssertEqual(window.order, "1*+2")
    }

    func testTheBoxGoesWhenThePaneHasNoMoreRoomForIt() throws {
        for size in [NSSize(width: 500, height: 600), NSSize(width: 1000, height: 260)] {
            try open(panes: 2, printing: "seq 1 300")
            defer { window.window.orderOut(nil) }
            window.tabs.askClaudeAboutOutput(nil)
            let pane = window[1], box = try XCTUnwrap(pane.output.box)
            window.window.setContentSize(NSSize(width: 1100, height: 700))
            window.window.contentView?.layoutSubtreeIfNeeded()
            pane.showLink()
            XCTAssertTrue(pane.output.box === box, "a larger pane keeps it")
            window.window.setContentSize(size)
            window.window.contentView?.layoutSubtreeIfNeeded()
            pane.showLink()
            XCTAssertNil(pane.output.box, "\(box.frame) in \(pane.bounds)")
            XCTAssertEqual(window.order, "1*+2")
        }
    }
}
