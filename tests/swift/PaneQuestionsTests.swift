import AppKit
import XCTest
@testable import UpaaKit

/// What an ssh asks in a pane, in the box over it (#540).
@MainActor
final class PaneQuestionsTests: XCTestCase {
    private var answers: [String?] = []

    private func ask(_ words: String, in pane: TerminalView) -> () -> Void {
        let asker = SSHAsker(pid: 1, shell: pane.session.pid, words: "Claude Code › git fetch › ssh", command: "ssh a@b")
        return pane.questions.ask(SSHQuestion(words, hint: ""), by: asker) { self.answers.append($0) }
    }

    private func button(_ title: String, in view: NSView) throws -> NSButton {
        func buttons(in view: NSView) -> [NSButton] { view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) } }
        return try XCTUnwrap(buttons(in: view).first { $0.title == title }, title)
    }

    func testTheKeyboardStaysInTheTerminalUntilTheFieldIsClicked() throws {
        let window = try WindowOfNumberedPanes(config: "")
        _ = ask("a@b's password: ", in: window[1])
        let box = try XCTUnwrap(window[1].questions.box)
        XCTAssertTrue(window.window.firstResponder === window[1])
        _ = try box.label("Password: a@b")
        let field = try XCTUnwrap(box.field)
        XCTAssertTrue(window.window.makeFirstResponder(field))
        XCTAssertTrue(box.hasKeyboard)
        field.stringValue = "open sesame"
        try button("Continue", in: box).performClick(nil)
        XCTAssertEqual(answers, ["open sesame"])
        XCTAssertEqual(field.stringValue, "", "nothing of it stays")
        XCTAssertNil(window[1].questions.box)
        XCTAssertTrue(window.window.firstResponder === window[1], "typing goes on in the terminal")
    }

    func testCancelGivesNoAnswer() throws {
        let window = try WindowOfNumberedPanes(config: "")
        _ = ask("a@b's password: ", in: window[1])
        let box = try XCTUnwrap(window[1].questions.box)
        box.field?.stringValue = "open"
        try button("Cancel", in: box).performClick(nil)
        XCTAssertEqual(answers, [nil])
        XCTAssertNil(window[1].questions.current)
    }

    func testAHostIsAnsweredWithYesOnlyByItsButton() throws {
        let window = try WindowOfNumberedPanes(config: "")
        _ = ask("The authenticity of host 'b (1.2.3.4)' can't be established.\nGo on (yes/no)? ", in: window[1])
        let box = try XCTUnwrap(window[1].questions.box)
        XCTAssertNil(box.field)
        let connect = try button("Connect", in: box)
        XCTAssertEqual(connect.keyEquivalent, "", "Return in the terminal does not press it")
        connect.performClick(nil)
        XCTAssertEqual(answers, ["yes"])
    }

    func testSeveralAreAskedOneAfterAnother() throws {
        let window = try WindowOfNumberedPanes(config: "")
        let takeBackFirst = ask("a@first's password: ", in: window[1])
        let takeBackSecond = ask("a@second's password: ", in: window[1])
        _ = ask("a@third's password: ", in: window[1])
        XCTAssertEqual(window[1].questions.current?.title, "Password: a@first")
        takeBackSecond()
        XCTAssertEqual(window[1].questions.current?.title, "Password: a@first")
        takeBackFirst()
        XCTAssertEqual(window[1].questions.current?.title, "Password: a@third")
        XCTAssertEqual(answers, [nil, nil])
        takeBackFirst()
        XCTAssertEqual(answers.count, 2, "each is answered once")
    }

    func testItsTabWaitsForTheUserMeanwhile() throws {
        let window = try WindowOfNumberedPanes(config: "")
        window.tabs.newTab(nil)
        XCTAssertEqual(window.order, "1 2*")
        let takeBack = ask("a@b's password: ", in: window[1])
        let waiting = try XCTUnwrap(window.tabs.waitingTabs.first)
        XCTAssertEqual(waiting.pane, window[1].session.pid)
        XCTAssertEqual(waiting.wait.need, .ssh)
        XCTAssertEqual(waiting.wait.message, "Password: a@b")
        takeBack()
        XCTAssertTrue(window.tabs.waitingTabs.isEmpty)
    }
}
