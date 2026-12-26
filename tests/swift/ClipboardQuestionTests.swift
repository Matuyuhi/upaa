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
        wait(for: [answered], timeout: 5)
        return given
    }

    private func click(_ isClicked: (NSButton) -> Bool) throws -> String? {
        try answer { try XCTUnwrap($0.buttons.first(where: isClicked)).performClick(nil) }
    }

    /// An alert in a test does not get the keyboard, so this clicks the button that Return presses.
    func testReturnGivesNothing() throws {
        XCTAssertNil(try click { $0.cell === $0.window?.defaultButtonCell })
    }

    func testOnlyLetItReadGivesTheText() throws {
        XCTAssertEqual(try click { $0.title == String(localized: "Let It Read") }, "secret")
        XCTAssertNil(try click { $0.title == String(localized: "Don't Let It Read") })
    }

    func testAnEndWithoutAnAnswerGivesNothing() throws {
        XCTAssertNil(try answer { [window] in window!.endSheet($0.window, returnCode: .cancel) })
    }

    /// What the box shows of a text and of files is in TypedLinesTests and TypedLinesViewTests.
    func testTheBoxShowsAllOfTheTextOrEachFile() throws {
        func shown(_ question: ClipboardQuestion) throws -> String {
            var views = [try XCTUnwrap(question.alert.accessoryView)]
            while !(views.last is NSTextView), let view = views.popLast() { views += view.subviews }
            return try XCTUnwrap(views.last as? NSTextView).string
        }
        let long = String(repeating: "a", count: 81)
        XCTAssertEqual(try shown(ClipboardQuestion(tab: "shell", text: long)), "\t1\t" + long)
        XCTAssertEqual(try shown(ClipboardQuestion(tab: "shell", text: "/a /b", files: ["/a", "/b"])), "\t1\t/a\n\t2\t/b")
    }
}
