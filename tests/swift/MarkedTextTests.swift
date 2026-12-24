import AppKit
import CUpaaCore
import XCTest
@testable import UpaaKit

/// What an input method gives while it composes, and what the core is told of it.
final class MarkedTextTests: XCTestCase {
    /// The parts, each underlined in its style.
    private func underlined(_ parts: [(String, NSUnderlineStyle)]) -> NSAttributedString {
        let whole = NSMutableAttributedString()
        for (text, style) in parts {
            whole.append(NSAttributedString(string: text, attributes: [.underlineStyle: style.rawValue]))
        }
        return whole
    }

    /// The selected part of the text, or where the insertion point is, as text before | after.
    private func selected(_ marked: MarkedText) -> String {
        let bytes = Array(marked.text.utf8)
        func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        return marked.selected.isEmpty
            ? text(0..<marked.selected.lowerBound) + "|" + text(marked.selected.lowerBound..<bytes.count) : text(marked.selected)
    }

    func testTheClauseIsWhatIsSelectedOrUnderlinedThick() { // #626
        let none = NSRange(location: 6, length: 0)
        // Apple's input method selects the clause and underlines it thick. Google's does not select it.
        let clauses = underlined([("一覧へ", .single), ("戻る", .thick), ("と", .single)])
        let texts: [(Any, NSRange, String)] = [
            (clauses, NSRange(location: 3, length: 2), "戻る"), (clauses, none, "戻る"), (clauses, NSRange(location: 0, length: 3), "一覧へ"),
            (underlined([("いちらんへ", .thick)]), NSRange(location: 5, length: 0), "いちらんへ|"),
            (underlined([("いちらんへ", .thick)]), NSRange(location: 2, length: 0), "いち|らんへ"),
            (underlined([("一覧へ", .thick)]), NSRange(location: 0, length: 3), "一覧へ"),
            (underlined([("いちらんへ", .single)]), NSRange(location: 5, length: 0), "いちらんへ|"),
            ("ka", NSRange(location: 2, length: 0), "ka|"), ("", none, "|"),
        ]
        for (text, range, expected) in texts { XCTAssertEqual(selected(MarkedText(text, selected: range)), expected) }
    }

    func testARangeThatIsNotInTheTextIsCutToIt() {
        let ranges: [(NSRange, String)] = [
            (NSRange(location: NSNotFound, length: 0), "a😀b|"), (NSRange(location: 1, length: 9), "😀b"),
            (NSRange(location: NSNotFound, length: NSNotFound), "a😀b|"), (NSRange(location: -1, length: 0), "|a😀b"),
            // In the middle of the emoji, which takes two of UTF-16.
            (NSRange(location: 2, length: 0), "a|😀b"),
        ]
        for (range, expected) in ranges { XCTAssertEqual(selected(MarkedText("a😀b", selected: range)), expected, "\(range)") }
    }

    func testTheCoreGetsTheTextAndTheRangeInItsBytes() {
        MarkedText("一覧へ", selected: NSRange(location: 1, length: 2)).withCore { preedit in
            let bytes = UnsafeBufferPointer(start: preedit.pointee.text, count: preedit.pointee.len)
            XCTAssertEqual(String(decoding: bytes, as: UTF8.self), "一覧へ")
            XCTAssertEqual([preedit.pointee.selected_start, preedit.pointee.selected_len], [3, 6])
        }
    }
}
