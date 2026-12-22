import XCTest
@testable import UpaaKit

/// What the questions before text is typed into a pane show of it.
final class TypedTextTests: XCTestCase {
    func testWhatWouldNotBeSeenIsShown() {
        for (text, shown) in [
            ("", ""),
            ("ls -la\r", "ls -la^M"),
            ("a\tb\n\u{1b}[A\u{7f}", "a^Ib^J^[[A^?"),
            ("a\u{9b}b\u{85}", "a<U+9B>b<U+85>"),
            // Nothing wide, the other direction, a new line, an ideograph's place.
            ("a\u{200b}b\u{202e}c\u{2028}d\u{3164}", "a<U+200B>b<U+202E>c<U+2028>d<U+3164>"),
            ("git\u{200d}hub", "git<U+200D>hub"),
            ("\u{e0041}", "<U+E0041>"),
            ("日本語 é ü ｶﾞ", "日本語 é ü ｶﾞ"),
            ("👩‍💻 ❤️ 👍🏽", "👩‍💻 ❤️ 👍🏽"),
        ] {
            XCTAssertEqual(TypedText.visible(text), shown)
        }
    }

    func testALongTextIsCut() {
        let most = String(repeating: "a", count: 200)
        XCTAssertEqual(TypedText.visible(most), most)
        XCTAssertEqual(TypedText.visible(most + "b"), most + "…")
    }
}
