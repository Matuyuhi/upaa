import AppKit
import XCTest
@testable import UpaaKit

/// The box with the lines of a text, in the question before it is typed.
@MainActor
final class TypedLinesViewTests: XCTestCase {
    private func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    /// The box's text, and the note below it.
    private func parts(_ text: String) throws -> (text: NSTextView, scrolls: Bool, note: String?) {
        let views = descendants(TypedLinesView(TypedLines(text)))
        let view = try XCTUnwrap(views.compactMap { $0 as? NSTextView }.first)
        let scroll = try XCTUnwrap(view.enclosingScrollView)
        return (view, view.frame.height > scroll.contentSize.height, views.compactMap { ($0 as? NSTextField)?.stringValue }.first)
    }

    func testEachLineHasItsNumberAndAMarkWhereReturnIsPressed() throws {
        XCTAssertEqual(try parts("cd ~/web\nnpm ci").text.string, "\t1\tcd ~/web\u{2009}↵\n\t2\tnpm ci")
    }

    func testWhatWouldNotBeSeenStandsOut() throws {
        let text = try parts("git\u{200b} status\n").text
        func color(_ part: String) -> NSColor? {
            let place = (text.string as NSString).range(of: part).location
            return text.textStorage?.attribute(.foregroundColor, at: place, effectiveRange: nil) as? NSColor
        }
        XCTAssertNotNil(color("<U+200B>"))
        XCTAssertNotEqual(color("<U+200B>"), color("git"))
        XCTAssertEqual(color("status"), color("git"))
    }

    func testMoreThanTenRowsScrollAndTheNoteSaysHowManyLines() throws {
        let ten = try parts(String(repeating: "ls\n", count: 10))
        XCTAssertFalse(ten.scrolls)
        XCTAssertNil(ten.note)
        let eleven = try parts(String(repeating: "ls\n", count: 11))
        XCTAssertTrue(eleven.scrolls)
        XCTAssertEqual(eleven.note, String(localized: "Lines in all: \(11). Scroll to see the rest."))
        // One line that wraps to more rows than fit.
        let long = try parts(String(repeating: "a", count: 1000))
        XCTAssertTrue(long.scrolls)
        XCTAssertEqual(long.note, String(localized: "Lines in all: \(1). Scroll to see the rest."))
    }

    func testTheNoteSaysWhatIsLeftOut() throws {
        XCTAssertEqual(try parts(String(repeating: "ls\n", count: 1234)).note, String(localized: "Lines not shown: \(1034)"))
        let long = try parts(String(repeating: "a", count: 20_003))
        XCTAssertEqual(long.note, String(localized: "Characters not shown: \(3)"))
        XCTAssertTrue(long.text.string.hasSuffix("a…"))
    }

    /// As it opens a question, VoiceOver reads the texts it finds right in it, not those in a scroll area.
    func testVoiceOverFindsTheTextRightInTheQuestion() {
        let found = NSAccessibility.unignoredChildren(from: [TypedLinesView(TypedLines("cd ~/web\nnpm ci"))])
        XCTAssertEqual(found.compactMap { $0 as? NSTextView }.map { $0.accessibilityRole() }, [.staticText])
    }
}
