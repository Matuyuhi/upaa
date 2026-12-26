import AppKit
import XCTest
@testable import UpaaKit

/// The box with the lines of a text, in the question before it is typed.
@MainActor
final class TypedLinesViewTests: XCTestCase {
    private func descendants(_ view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants($0) }
    }

    /// The box's text, and the note below it, which has to fit in its one line.
    private func parts(_ text: String, keepsNewlines: Bool = false) throws -> (text: NSTextView, scrolls: Bool, note: String?) {
        try parts(TypedLines(text, keepsNewlines: keepsNewlines))
    }

    private func parts(_ lines: TypedLines) throws -> (text: NSTextView, scrolls: Bool, note: String?) {
        let views = descendants(TypedLinesView(lines))
        let view = try XCTUnwrap(views.compactMap { $0 as? NSTextView }.first)
        let scroll = try XCTUnwrap(view.enclosingScrollView)
        let note = views.compactMap { $0 as? NSTextField }.first
        if let note { XCTAssertLessThanOrEqual(note.intrinsicContentSize.width, note.frame.width, note.stringValue) }
        return (view, view.frame.height > scroll.contentSize.height, note?.stringValue)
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

    func testMoreThanTenRowsScrollAndTheNoteSaysHowManyLinesOrCharacters() throws {
        let ten = try parts(String(repeating: "ls\n", count: 10))
        XCTAssertFalse(ten.scrolls)
        XCTAssertNil(ten.note)
        let eleven = try parts(String(repeating: "ls\n", count: 11))
        XCTAssertTrue(eleven.scrolls)
        XCTAssertEqual(eleven.note, String(localized: "Lines in all: \(11). Scroll to see the rest."))
        // One line that wraps to more rows than fit.
        let long = try parts(String(repeating: "a", count: 1000))
        XCTAssertTrue(long.scrolls)
        XCTAssertEqual(long.note, String(localized: "Characters in all: \(1000). Scroll to see the rest."))
        // Without the line break after it.
        XCTAssertEqual(try parts(String(repeating: "a", count: 1000) + "\n").note, long.note)
    }

    /// #702.
    func testTheEndOfALongOutputShowsFirstWithTheNumbersItsLinesHave() throws {
        let long = try parts(TypedLines(endOf: (1...1840).map { "line \($0)" }.joined(separator: "\n")))
        XCTAssertTrue(long.text.string.hasPrefix("\t1641\tline 1641\n"))
        XCTAssertTrue(long.text.string.hasSuffix("\t1840\tline 1840"))
        XCTAssertEqual(try XCTUnwrap(long.text.enclosingScrollView).contentView.bounds.maxY, long.text.frame.height, accuracy: 1)
        XCTAssertEqual(long.note, String(localized: "Long, so only the last lines go: \(200)"))
        XCTAssertNil(try parts(TypedLines(endOf: "one\ntwo")).note)
        XCTAssertEqual(try parts(TypedLines(endOf: String(repeating: "a", count: 20_001))).note,
                       String(localized: "Long, so only the last characters go: \(20_000)"))
    }

    /// In the question before a program reads the clipboard (#690).
    func testTheNoteSaysHowManyFilesAProgramGets() throws {
        func files(_ count: Int) throws -> String? { try parts(TypedLines(files: Array(repeating: "/tmp/a", count: count))).note }
        XCTAssertNil(try files(1))
        XCTAssertEqual(try files(3), String(localized: "Files: \(3). Given as one line, with spaces between."))
        XCTAssertEqual(try files(11), String(localized: "Files in all: \(11). Scroll to see the rest."))
    }

    func testTheNoteSaysWhatIsLeftOut() throws {
        XCTAssertEqual(try parts(String(repeating: "ls\n", count: 1234)).note, String(localized: "Lines not shown: \(1034)"))
        let long = try parts(String(repeating: "a", count: 20_003))
        XCTAssertEqual(long.note, String(localized: "Characters not shown: \(3)"))
        XCTAssertTrue(long.text.string.hasSuffix("a…"))
        // With the Return of upaa send --enter among it.
        let left = String(localized: "Characters not shown: \(1_000_001)")
        XCTAssertEqual(try parts(String(repeating: "a", count: 1_020_000) + "\r", keepsNewlines: true).note,
                       String(localized: "\(left). Then presses Return."))
    }

    /// The tests run in English, so the longest note in Japanese is put together from the app's file.
    func testTheNoteFitsInJapaneseToo() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let japanese = try XCTUnwrap(Bundle(url: root.appendingPathComponent("Resources/ja.lproj")))
        func text(_ key: String, _ value: CVarArg) -> String {
            String.localizedStringWithFormat(japanese.localizedString(forKey: key, value: nil, table: nil), value)
        }
        let note = text("%@. Then presses Return.", text("Characters not shown: %lld", 1_000_001))
        XCTAssertTrue(note.hasSuffix("最後に Return を押します。"), note)
        XCTAssertLessThanOrEqual(Chrome.label(note, size: Chrome.smallText).intrinsicContentSize.width,
                                 TypedLinesView(TypedLines("ls")).frame.width)
    }

    /// As it opens a question, VoiceOver reads the texts it finds right in it, not those in a scroll area.
    func testVoiceOverFindsTheTextRightInTheQuestion() {
        let found = NSAccessibility.unignoredChildren(from: [TypedLinesView(TypedLines("cd ~/web\nnpm ci"))])
        XCTAssertEqual(found.compactMap { $0 as? NSTextView }.map { $0.accessibilityRole() }, [.staticText])
    }

    /// That the window gives the box these keys is in tests/screens/typed-text.sh (#526).
    func testTheKeysThatMoveThroughATextScrollTheBox() throws {
        let view = TypedLinesView(TypedLines(String(repeating: "ls\n", count: 40)))
        let text = try XCTUnwrap(descendants(view).compactMap { $0 as? NSTextView }.first)
        let scroll = try XCTUnwrap(text.enclosingScrollView)
        let (height, bottom) = (scroll.contentSize.height, text.frame.height - scroll.contentSize.height)
        func press(_ key: NSEvent.SpecialKey, _ modifiers: NSEvent.ModifierFlags = []) throws -> Bool {
            let character = String(key.unicodeScalar)
            return view.performKeyEquivalent(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers.union(.function), timestamp: 0, windowNumber: 0, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: 0)))
        }
        // Where each key leaves the text, and the next one begins. The scrolling may be animated.
        let moves: [(NSEvent.SpecialKey, ClosedRange<CGFloat>)] = [
            (.downArrow, 1 ... height / 2), (.upArrow, 0 ... 0), (.pageDown, height / 2 ... height), (.pageUp, 0 ... 0),
            (.end, bottom - 1 ... bottom), (.home, 0 ... 0),
        ]
        for (index, (key, place)) in moves.enumerated() {
            XCTAssertTrue(try press(key))
            let end = Date(timeIntervalSinceNow: 5)
            while !place.contains(scroll.contentView.bounds.minY), Date() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
            XCTAssertTrue(place.contains(scroll.contentView.bounds.minY), "move \(index) went to \(scroll.contentView.bounds.minY)")
        }
        // Return and Escape are the buttons', and a key with Command is the menus'.
        XCTAssertFalse(try press(.carriageReturn))
        XCTAssertFalse(try press(.init(rawValue: 0x1b)))
        XCTAssertFalse(try press(.home, .command))
    }
}
