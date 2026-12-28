import AppKit
import XCTest
@testable import UpaaKit

/// upaa wait while upaa itself waits for the user.
@MainActor
final class RemoteControlWaitTests: RemoteControlTestCase {
    /// What is looked at again and again, also while an alert shows.
    private var look: () -> Void = {}

    override func setUp() async throws {
        try await super.setUp()
        try ClaudeConfigFolder.empty()
    }

    override func tearDown() async throws {
        try await super.tearDown()
        try ClaudeConfigFolder.remove()
    }

    @objc private func lookAgain() {
        look()
        perform(#selector(lookAgain), with: nil, afterDelay: 0.1, inModes: [.common])
    }

    /// An alert, like an open menu, runs the main run loop in a mode of its own, where neither came until it was answered (#761).
    func testUnderAnAlertItKeepsItsTimeoutAndTellsThatClaudeCodeFinished() throws {
        window = try WindowOfNumberedPanes(config: "", script: ReportedCommand.script(printing: "true"))
        wait(for: "program") { window[1].session.foreground != nil }
        let claude = try XCTUnwrap(window[1].session.foreground)
        try ClaudeConfigFolder.write(#"{"status":"busy"}"#, for: claude)
        window.tabs.readClaude()
        let short = try start(["wait", "--pane", id(1), "--timeout", "1"]), long = try start(["wait", "--pane", id(1)])

        // The status is read every few seconds, and has to stay for as long.
        let limit = Date(timeIntervalSinceNow: 20)
        look = {
            if !short.process.isRunning { try? ClaudeConfigFolder.write(#"{"status":"idle"}"#, for: claude) }
            guard !long.process.isRunning || Date() > limit else { return }
            NSApp.stopModal()
            // The alert's loop looks at that only after an event.
            if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                              windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(event, atStart: true)
            }
        }
        lookAgain()
        NSAlert().runModal()
        NSObject.cancelPreviousPerformRequests(withTarget: self)

        // One that goes on after the alert is stopped, and has no answer.
        for run in [short, long] { run.process.terminate() }
        XCTAssertEqual(end(short).text, "upaa: The pane is still busy.\n")
        XCTAssertEqual(end(long).text, "idle\n")
    }
}
