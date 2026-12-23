import AppKit
import XCTest
@testable import UpaaKit

/// Which pane the upaa command reaches, and whether it may: what it types into the wrong one could run there.
@MainActor
final class RemoteControlPanesTests: XCTestCase {
    /// The command itself, in the app that scripts/test.sh builds before it runs these tests.
    private static let command = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("build/upaa.app/Contents/MacOS/upaa")
    /// How long a command may take on a busy machine.
    private static let limit: TimeInterval = 20

    private struct Run {
        let process = Process()
        let output = Pipe()
        let ended: XCTestExpectation
    }

    private var remote: RemoteControl!
    private var window: WindowOfNumberedPanes!

    override func setUp() async throws {
        remote = RemoteControl()
        remote.enabled = true
        remote.windows = { [weak self] in [self?.window?.tabs].compactMap { $0 } }
    }

    override func tearDown() async throws {
        remote.enabled = false
        unsetenv("UPAA_SOCKET")
        // A question shows it.
        window?.window.orderOut(nil)
        window = nil
    }

    /// Starts the command outside of any pane.
    private func start(_ arguments: [String]) throws -> Run {
        let run = Run(ended: expectation(description: arguments.joined(separator: " ")))
        run.process.executableURL = Self.command
        run.process.arguments = arguments
        run.process.environment = ["UPAA_SOCKET": RemoteControl.path]
        run.process.standardOutput = run.output
        run.process.standardError = run.output
        run.process.terminationHandler = { [ended = run.ended] _ in ended.fulfill() }
        try run.process.run()
        return run
    }

    /// Its exit code and what it printed.
    private func end(_ run: Run) -> (code: Int32, text: String) {
        wait(for: [run.ended], timeout: Self.limit)
        guard !run.process.isRunning else {
            run.process.terminate()
            return (-1, "it did not end")
        }
        return (run.process.terminationStatus, String(decoding: run.output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    private func upaa(_ arguments: String...) throws -> (code: Int32, text: String) { end(try start(arguments)) }

    private func id(_ number: Int) -> String { String(window[number].session.pid) }

    /// Chooses what the command may do in the tab, in the tab's menu.
    private func choose(_ access: RemoteAccess, tab index: Int) throws {
        let menu = NSMenu()
        window.tabs.tabMenu.fill(menu, for: window.tabs.tabs[index])
        let item = try XCTUnwrap(menu.items.first { $0.representedObject != nil && $0.tag == access.rawValue })
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }

    /// Answers the question on the window with the button of this title.
    private func press(_ title: String) throws {
        func buttons(in view: NSView) -> [NSButton] {
            view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
        }
        wait(for: "question") { window.window.attachedSheet != nil }
        let sheet = try XCTUnwrap(window.window.attachedSheet?.contentView)
        try XCTUnwrap(buttons(in: sheet).first { $0.title == title }, title).performClick(nil)
        wait(for: "end of the question") { window.window.attachedSheet == nil }
    }

    func testItReachesOnlyThePaneItNames() throws {
        window = try WindowOfNumberedPanes()
        window.tabs.splitRight(nil)
        window.tabs.newTab(nil)
        XCTAssertEqual(window.order, "1+2 3*")
        for tab in 0...1 { try choose(.allow, tab: tab) }
        for number in 1...3 {
            XCTAssertEqual(try upaa("send", "--pane", id(number), "for\(number)").code, 0)
            XCTAssertTrue(window[number].session.waitForText("for\(number)"))
        }
        for number in 1...3 {
            let text = try upaa("read", "--pane", id(number)).text
            for other in 1...3 { XCTAssertEqual(text.contains("for\(other)"), other == number, "pane \(number): \(text)") }
        }
        XCTAssertEqual(try upaa("close", "--pane", id(2)).code, 0)
        XCTAssertEqual(window.order, "1 3*")
    }

    func testWithNoSuchPaneItDoesNothing() throws {
        window = try WindowOfNumberedPanes()
        try choose(.allow, tab: 0)
        // Outside of a pane, one has to be named.
        let panes: [[String]] = [[], ["--pane", ""], ["--pane", "0"], ["--pane", "-1"], ["--pane", id(1) + "0"], ["--pane", " " + id(1)]]
        for pane in panes {
            XCTAssertEqual(end(try start(["send"] + pane + ["typed"])).code, 1, "send \(pane)")
            XCTAssertEqual(end(try start(["close"] + pane)).code, 1, "close \(pane)")
        }
        XCTAssertEqual(window.order, "1*")
        XCTAssertFalse(window[1].session.plainText().contains("typed"))
    }

    /// Panes that run each line typed into them.
    private func windowWithShells() throws -> WindowOfNumberedPanes {
        try WindowOfNumberedPanes(script: #"printf ready; while read -r line; do eval "$line"; done"#)
    }

    func testInAPaneItIsForThatPaneUnlessItNamesAnother() throws {
        window = try windowWithShells()
        window.tabs.newTab(nil)
        window.tabs.newTab(nil)
        window.tabs.showTab(window.item(1))
        XCTAssertEqual(window.order, "1* 2 3")
        for tab in 0...2 { try choose(.allow, tab: tab) }
        window[3].session.write("'\(Self.command.path)' close\n")
        wait(for: "end of pane 3") { window.order == "1* 2" }
        window[1].session.write("'\(Self.command.path)' close --pane \(id(2))\n")
        wait(for: "end of pane 2") { window.order == "1*" }
    }

    func testATabThatDeniesItIsLeftAlone() throws {
        window = try WindowOfNumberedPanes()
        window.tabs.newTab(nil)
        try choose(.allow, tab: 0)
        try choose(.deny, tab: 1)
        XCTAssertEqual(try upaa("send", "--pane", id(2), "typed").code, 1)
        let read = try upaa("read", "--pane", id(2))
        XCTAssertEqual(read.code, 1)
        XCTAssertFalse(read.text.contains("ready"), read.text)
        XCTAssertEqual(try upaa("close", "--pane", id(2)).code, 1)
        XCTAssertEqual(window.order, "1 2*")
        XCTAssertFalse(window[2].session.plainText().contains("typed"))
    }

    /// Whichever tab the new pane opens from.
    func testTheTabItRunsInSaysWhetherItRunsACommandInANewPane() throws {
        window = try windowWithShells()
        window.tabs.newTab(nil)
        for (tab, access, code) in [(0, RemoteAccess.allow, 0), (1, .deny, 1)] {
            try choose(access, tab: tab)
            let other = id(2 - tab)
            window[tab + 1].session.write("'\(Self.command.path)' new-tab --pane \(other) --run 'echo r\"\"an'; echo \"code$?\"\n")
            wait(for: "answer in pane \(tab + 1)") { window[tab + 1].session.plainText().contains("code\(code)") }
        }
        XCTAssertEqual(window.order, "1 2 3*", "only pane 1 may")
        // Not in the line as it was typed, which the pane shows too.
        wait(for: "command") { window[3].session.plainText().contains("ran") }
    }

    /// A tab asks until it is set otherwise.
    func testATabThatAsksIsTypedIntoOnlyOnceAllowed() throws {
        window = try WindowOfNumberedPanes()
        let first = try start(["send", "--pane", id(1), "first"])
        try press("Deny")
        XCTAssertEqual(end(first).code, 1)
        let second = try start(["send", "--pane", id(1), "second"])
        try press("Allow")
        XCTAssertEqual(end(second).code, 0)
        XCTAssertTrue(window[1].session.waitForText("second"))
        XCTAssertFalse(window[1].session.plainText().contains("first"))
    }

    func testACommandThatIsStoppedTakesItsQuestionWithIt() throws {
        window = try WindowOfNumberedPanes()
        let stopped = try start(["send", "--pane", id(1), "typed"])
        wait(for: "question") { window.window.attachedSheet != nil }
        // Another one does not wait behind the question.
        XCTAssertEqual(try upaa("read", "--pane", id(1)).code, 1)
        XCTAssertNotNil(window.window.attachedSheet)
        stopped.process.terminate()
        _ = end(stopped)
        wait(for: "end of the question") { window.window.attachedSheet == nil }
        XCTAssertFalse(window[1].session.plainText().contains("typed"))
    }
}
