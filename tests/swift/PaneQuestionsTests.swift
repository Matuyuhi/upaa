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
        try box.button("Continue").performClick(nil)
        XCTAssertEqual(answers, ["open sesame"])
        XCTAssertEqual(field.stringValue, "", "nothing of it stays")
        XCTAssertNil(window[1].questions.box)
        XCTAssertTrue(window.window.firstResponder === window[1], "typing goes on in the terminal")
    }

    func testAPaneThatAsksInASplitTabIsNotFadedAndClickingItsFieldSelectsIt() throws {
        let window = try WindowOfNumberedPanes(config: "")
        window.tabs.splitRight(nil)
        XCTAssertEqual(window.order, "1+2*")
        XCTAssertEqual(window[1].alphaValue, Chrome.inactivePaneAlpha)
        let takeBack = ask("a@b's password: ", in: window[1])
        XCTAssertEqual(window[1].alphaValue, 1)
        XCTAssertTrue(window.window.makeFirstResponder(window[1].questions.box?.field))
        XCTAssertEqual(window[2].alphaValue, Chrome.inactivePaneAlpha, "Cmd-W closes the pane that asks, not this one")
        takeBack()
        XCTAssertTrue(window.tabs.tabs[0].focus === window[1])
        // Nothing gets the keys once it goes by itself, not with Tab either.
        for key in ["", "a", "\t"] {
            if !key.isEmpty { window.window.sendEvent(try .key(key)) }
            XCTAssertTrue(window.window.firstResponder === window.window, "\(key): \(String(describing: window.window.firstResponder))")
        }
    }

    func testAPaneThatClosesUnderItsQuestionLeavesTheKeysToNoOther() throws {
        let window = try WindowOfNumberedPanes(config: "")
        window.tabs.splitRight(nil)
        window.tabs.newTab(nil)
        window.tabs.showTab(window.item(1))
        _ = ask("a@b's password: ", in: window[1])
        window.window.makeFirstResponder(window[1].questions.box?.field)
        for (number, left) in [(1, "2 3"), (2, "3")] {
            window[number].session.onExit?()
            XCTAssertEqual(window.order, left)
            XCTAssertTrue(window.window.firstResponder === window.window, "pane \(number)")
        }
    }

    /// Answers with the keyboard in the field, or left in the terminal.
    private func answer(typed: Bool, in window: WindowOfNumberedPanes) throws {
        let box = try XCTUnwrap(window[1].questions.box)
        if typed { window.window.makeFirstResponder(box.field) }
        try box.button("Continue").performClick(nil)
    }

    func testTheKeyboardIsInTheFieldAgainWhenSshAsksTheSameAgain() throws {
        for (typed, next, goesOn) in [
            (true, "a@b's password: ", true), (false, "a@b's password: ", false), (true, "a@c's password: ", false),
        ] {
            let window = try WindowOfNumberedPanes(config: "")
            _ = ask("a@b's password: ", in: window[1])
            try answer(typed: typed, in: window)
            _ = ask(next, in: window[1])
            XCTAssertEqual(window[1].questions.box?.hasKeyboard, goesOn, "\(typed) \(next)")
        }
    }

    func testOnceTheTerminalIsUsedItKeepsTheKeyboardWhenSshAsksAgain() throws {
        TerminalView.lastSelection = "x"
        for (name, use) in [
            ("a key", { $0.keyDown(with: try .key("x")) }), ("a paste", { $0.pasteSelection(nil) }),
            ("a click", { $0.mouseDown(with: PointerEvent(at: .zero)) }),
        ] as [(String, (TerminalView) throws -> Void)] {
            let window = try WindowOfNumberedPanes(config: "")
            _ = ask("a@b's password: ", in: window[1])
            try answer(typed: true, in: window)
            try use(window[1])
            _ = ask("a@b's password: ", in: window[1])
            XCTAssertTrue(window.window.firstResponder === window[1], name)
        }
    }

    func testEachQuestionThatShowsCallsForTheUserInTheDock() throws {
        let window = try WindowOfNumberedPanes(config: "")
        var calls = 0
        window.tabs.onBells = { if $0 == .question { calls += 1 } }
        let takeBackFirst = ask("a@first's password: ", in: window[1])
        XCTAssertEqual(calls, 1)
        let takeBackSecond = ask("a@second's password: ", in: window[1])
        XCTAssertEqual(calls, 1, "not while it waits behind the first")
        takeBackFirst()
        XCTAssertEqual(calls, 2)
        takeBackSecond()
        XCTAssertEqual(calls, 2, "nor when one goes away")
        XCTAssertEqual(window.tabs.bells, 0, "the badge counts bells only")
    }

    func testAWrongAnswerIsToldWhenSshAsksAgain() throws {
        let window = try WindowOfNumberedPanes(config: "")
        let wrong = String(localized: "That was not accepted. Try again.")
        for (words, again) in [("a@b's password: ", false), ("a@b's password: ", true), ("a@c's password: ", false)] {
            _ = ask(words, in: window[1])
            let box = try XCTUnwrap(window[1].questions.box)
            XCTAssertEqual(box.words.contains(wrong), again, words)
            try box.button("Continue").performClick(nil)
        }
    }

    /// The pane is 400 high and the box 100, so it covers 290 to 390 under the top and 10 to 110 over the bottom.
    func testTheBoxLeavesTheRowsAroundTheCursorFree() {
        for (y, height, now, isAtTop) in [
            (200, 20, true, true), (200, 20, false, false),
            (20, 20, false, true), (20, 20, true, true),
            (350, 20, true, false), (350, 20, false, false),
            // Two rows above and below it are kept free as well: up to 290 and down to 110.
            (230, 20, true, true), (231, 20, true, false),
            (150, 20, false, false), (149, 20, false, true),
            // A row so high that the box covers it at either place.
            (200, 60, true, true), (200, 60, false, false),
        ] as [(CGFloat, CGFloat, Bool, Bool)] {
            let cursor = NSRect(x: 0, y: y, width: 10, height: height)
            XCTAssertEqual(PaneQuestions.isAtTop(now: now, height: 100, over: cursor, finding: false, top: 400), isAtTop,
                           "\(y) \(height) \(now)")
        }
    }

    func testTheBoxLeavesTheFindBarFreeAndStaysWithNoCursorInView() {
        // The box covers this one under the top.
        let high = NSRect(x: 0, y: 350, width: 10, height: 20)
        for (now, cursor, finding, isAtTop) in [
            (false, high, true, true), (true, high, true, true), (false, nil, true, true),
            (false, nil, false, false), (true, nil, false, true),
        ] as [(Bool, NSRect?, Bool, Bool)] {
            XCTAssertEqual(PaneQuestions.isAtTop(now: now, height: 100, over: cursor, finding: finding, top: 400), isAtTop)
        }
    }

    func testTheWordsTakeTheWholeWidth() throws {
        let window = try WindowOfNumberedPanes(config: "")
        _ = ask("The authenticity of host 'b (1.2.3.4)' can't be established.\n"
            + "ED25519 key fingerprint is SHA256:LNJ6oTJGGwUHnkjdJ1q2HEVmSKGWpoOdDd+WorxU74c.", in: window[1])
        let box = try XCTUnwrap(window[1].questions.box)
        let fingerprint = try box.label("SHA256:LNJ6oTJGGwUHnkjdJ1q2HEVmSKGWpoOdDd+WorxU74c")
        XCTAssertGreaterThanOrEqual(fingerprint.frame.width, fingerprint.cell?.cellSize.width ?? .infinity, "in one line")
        XCTAssertEqual(fingerprint.convert(fingerprint.bounds, to: box).maxX, box.bounds.maxX, accuracy: 20)
    }

    func testCancelGivesNoAnswer() throws {
        let window = try WindowOfNumberedPanes(config: "")
        _ = ask("a@b's password: ", in: window[1])
        let box = try XCTUnwrap(window[1].questions.box)
        box.field?.stringValue = "open"
        try box.button("Cancel").performClick(nil)
        XCTAssertEqual(answers, [nil])
        XCTAssertNil(window[1].questions.current)
    }

    func testAHostIsAnsweredWithYesOnlyByItsButton() throws {
        let window = try WindowOfNumberedPanes(config: "")
        _ = ask("The authenticity of host 'b (1.2.3.4)' can't be established.\nGo on (yes/no)? ", in: window[1])
        let box = try XCTUnwrap(window[1].questions.box)
        XCTAssertNil(box.field)
        let connect = try box.button("Connect")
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
