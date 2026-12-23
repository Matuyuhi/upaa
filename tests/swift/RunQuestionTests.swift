import AppKit
import XCTest
@testable import UpaaKit

/// Which files run after the question about them.
@MainActor
final class RunQuestionTests: XCTestCase {
    /// Shows the question on a window, clicks the button, and returns whether the file runs.
    private func runs(cameFromTheInternet: Bool, _ isClicked: (NSButton) -> Bool) throws -> Bool {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .titled, backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        defer { window.close() }
        let question = RunQuestion(path: "/tmp/hello.command", cameFromTheInternet: cameFromTheInternet)
        let answered = expectation(description: "answered")
        var runs: Bool?
        question.alert.beginSheetModal(for: window) {
            runs = question.runs(after: $0)
            answered.fulfill()
        }
        try XCTUnwrap(question.alert.buttons.first(where: isClicked)).performClick(nil)
        wait(for: [answered], timeout: 5)
        return try XCTUnwrap(runs)
    }

    /// An alert in a test does not get the keyboard, so this clicks the button that Return presses.
    func testReturnRunsAFileUnlessItCameFromTheInternet() throws {
        for cameFromTheInternet in [false, true] {
            let ran = try runs(cameFromTheInternet: cameFromTheInternet) {
                $0.keyEquivalent == "\r" || $0.cell === $0.window?.defaultButtonCell
            }
            XCTAssertEqual(ran, !cameFromTheInternet, "from the internet: \(cameFromTheInternet)")
        }
    }

    func testOnlyRunRunsIt() throws {
        for cameFromTheInternet in [false, true] {
            XCTAssertTrue(try runs(cameFromTheInternet: cameFromTheInternet) { $0.title == String(localized: "Run") })
            XCTAssertFalse(try runs(cameFromTheInternet: cameFromTheInternet) { $0.title == String(localized: "Cancel") })
            XCTAssertFalse(RunQuestion(path: "/tmp/hello.command", cameFromTheInternet: cameFromTheInternet).runs(after: .abort))
        }
    }
}
