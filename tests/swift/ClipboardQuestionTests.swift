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
    private func answer(_ answer: (NSAlert) -> Void) -> String? {
        let question = ClipboardQuestion(tab: "shell", text: "secret")
        let answered = expectation(description: "answered")
        var given: String?
        question.ask(on: window) {
            given = $0
            answered.fulfill()
        }
        answer(question.alert)
        wait(for: [answered], timeout: 10)
        return given
    }

    func testReturnGivesNothing() {
        XCTAssertNil(answer { $0.buttons.first { $0.keyEquivalent == "\r" }?.performClick(nil) })
    }

    func testOnlyLetItReadGivesTheText() {
        XCTAssertEqual(answer { $0.buttons.first { $0.title == String(localized: "Let It Read") }?.performClick(nil) }, "secret")
        XCTAssertNil(answer { $0.buttons.first { $0.title == String(localized: "Don't Let It Read") }?.performClick(nil) })
    }

    func testAnEndWithoutAnAnswerGivesNothing() {
        XCTAssertNil(answer { [window] in window!.endSheet($0.window, returnCode: .cancel) })
    }

    func testALongTextIsCut() {
        XCTAssertTrue(ClipboardQuestion(tab: "shell", text: "short").alert.informativeText.hasSuffix("short"))
        let long = ClipboardQuestion(tab: "shell", text: String(repeating: "a", count: 81)).alert.informativeText
        XCTAssertTrue(long.hasSuffix("\n" + String(repeating: "a", count: 80) + "…"))
    }
}
