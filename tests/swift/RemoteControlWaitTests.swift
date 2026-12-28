import AppKit
import XCTest
@testable import UpaaKit

/// upaa wait while upaa itself waits for the user.
@MainActor
final class RemoteControlWaitTests: RemoteControlTestCase {
    override func setUp() async throws {
        try await super.setUp()
        try ClaudeConfigFolder.empty()
    }

    override func tearDown() async throws {
        try await super.tearDown()
        try ClaudeConfigFolder.remove()
    }

    /// Neither came until the alert was answered (#761).
    func testUnderAnAlertItKeepsItsTimeoutAndTellsThatClaudeCodeFinished() throws {
        window = try WindowOfNumberedPanes(config: "", script: ReportedCommand.script(printing: "true"))
        wait(for: "program") { window[1].session.foreground != nil }
        let claude = try XCTUnwrap(window[1].session.foreground)
        try ClaudeConfigFolder.write(#"{"status":"busy"}"#, for: claude)
        window.tabs.readClaude()
        let short = try start(["wait", "--pane", id(1), "--timeout", "1"]), long = try start(["wait", "--pane", id(1)])

        // The status is read every few seconds, and has to stay for as long.
        waitUnderAnAlert {
            if !short.process.isRunning { try? ClaudeConfigFolder.write(#"{"status":"idle"}"#, for: claude) }
            return !long.process.isRunning
        }

        // One that goes on after the alert is stopped, and has no answer.
        for run in [short, long] { run.process.terminate() }
        XCTAssertEqual(end(short).text, "upaa: The pane is still busy.\n")
        XCTAssertEqual(end(long).text, "idle\n")
    }
}
