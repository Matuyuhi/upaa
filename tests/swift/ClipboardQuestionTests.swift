import AppKit
import XCTest
@testable import UpaaKit

/// What a program that asks for the clipboard gets.
@MainActor
final class ClipboardQuestionTests: XCTestCase {
    private var window: NSWindow!

    override func setUp() async throws {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
    }

    override func tearDown() async throws {
        window.close()
    }

    /// Asks, answers as given, and returns what the program gets.
    private func answer(_ answer: (NSAlert) throws -> Void) throws -> String? {
        let question = ClipboardQuestion(tab: "shell", text: "secret")
        let answered = expectation(description: "answered")
        var given: String?
        question.ask(on: window) {
            given = $0
            answered.fulfill()
        }
        try answer(question.alert)
        // Less than the time after which the question ends by itself.
        XCTAssertEqual(XCTWaiter().wait(for: [answered], timeout: 5), .completed,
                       "keys: \(question.alert.buttons.map(\.keyEquivalent)), default: \(question.alert.window.defaultButtonCell?.title ?? "none")")
        return given
    }

    private func click(_ title: String) throws -> String? {
        try answer { alert in try XCTUnwrap(alert.buttons.first { $0.title == title }).performClick(nil) }
    }

    func testReturnGivesNothing() throws {
        XCTAssertNil(try answer { try $0.press("\r", keyCode: 36) })
    }

    func testOnlyLetItReadGivesTheText() throws {
        XCTAssertEqual(try click(String(localized: "Let It Read")), "secret")
        XCTAssertNil(try click(String(localized: "Don't Let It Read")))
    }

    func testAnEndWithoutAnAnswerGivesNothing() throws {
        XCTAssertNil(try answer { [window] in window!.endSheet($0.window, returnCode: .cancel) })
    }

    func testALongTextIsCut() {
        XCTAssertTrue(ClipboardQuestion(tab: "shell", text: "short").alert.informativeText.hasSuffix("short"))
        let long = ClipboardQuestion(tab: "shell", text: String(repeating: "a", count: 81)).alert.informativeText
        XCTAssertTrue(long.hasSuffix("\n" + String(repeating: "a", count: 80) + "…"))
    }
}
