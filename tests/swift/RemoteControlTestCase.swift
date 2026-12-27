import AppKit
import XCTest
@testable import UpaaKit

/// Runs the upaa command itself against a window of this process.
@MainActor
class RemoteControlTestCase: XCTestCase {
    /// The command itself, in the app that scripts/test.sh builds before it runs these tests.
    static let command = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("build/upaa.app/Contents/MacOS/upaa")
    /// How long a command may take on a busy machine.
    private static let limit: TimeInterval = 20

    struct Run {
        let process = Process()
        let output = Pipe()
        let ended: XCTestExpectation
    }

    var remote: RemoteControl!
    var window: WindowOfNumberedPanes!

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
    func start(_ arguments: [String]) throws -> Run {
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
    func end(_ run: Run) -> (code: Int32, text: String) {
        wait(for: [run.ended], timeout: Self.limit)
        guard !run.process.isRunning else {
            run.process.terminate()
            return (-1, "it did not end")
        }
        return (run.process.terminationStatus, String(decoding: run.output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    func upaa(_ arguments: String...) throws -> (code: Int32, text: String) { end(try start(arguments)) }

    func id(_ number: Int) -> String { String(window[number].session.pid) }

    /// Chooses what the command may do in the tab, in the tab's menu.
    func choose(_ access: RemoteAccess, tab index: Int) throws {
        let menu = NSMenu()
        window.tabs.tabMenu.fill(menu, for: window.tabs.tabs[index])
        let item = try XCTUnwrap(menu.items.first { $0.representedObject != nil && $0.tag == access.rawValue })
        let action = try XCTUnwrap(item.action)
        XCTAssertTrue(NSApp.sendAction(action, to: item.target, from: item))
    }

    /// Answers the question on the window with the button of this title.
    func press(_ title: String) throws {
        func buttons(in view: NSView) -> [NSButton] {
            view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
        }
        wait(for: "question") { window.window.attachedSheet != nil }
        let sheet = try XCTUnwrap(window.window.attachedSheet?.contentView)
        try XCTUnwrap(buttons(in: sheet).first { $0.title == title }, title).performClick(nil)
        wait(for: "end of the question") { window.window.attachedSheet == nil }
    }
}
