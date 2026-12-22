import XCTest
@testable import UpaaKit

/// What the question before text is typed into a pane shows of it.
final class TypedTextTests: XCTestCase {
    func testWhatWouldNotBeSeenIsShown() {
        for (text, shown) in [
            ("", ""),
            ("ls -la\r", "ls -la^M"),
            ("a\tb\n\u{1b}[A\u{7f}", "a^Ib^J^[[A^?"),
            ("a\u{9b}b\u{85}", "a<U+9B>b<U+85>"),
            // Nothing wide, the other direction, a new line, a letter's place.
            ("a\u{200b}b\u{202e}c\u{2028}d\u{3164}", "a<U+200B>b<U+202E>c<U+2028>d<U+3164>"),
            ("\u{200d}git\u{200d}hub\u{fe0f}", "<U+200D>git<U+200D>hub<U+FE0F>"),
            ("👩\u{200d}\u{200d}\u{fe0f}\u{fe0f}", "👩\u{200d}<U+200D><U+FE0F><U+FE0F>"),
            ("\u{e0041}", "<U+E0041>"),
        ] {
            XCTAssertEqual(TypedText.visible(text), shown)
        }
    }

    func testLettersAndEmojiShowAsTheyAre() {
        // A kanji's variant and a Persian word, whose letters a selector and a non-joiner shape, among them.
        for text in ["日本語 é ü ｶﾞ", "葛\u{e0100}城", "می\u{200c}خواهم", "👩‍💻 ❤️ ❤️‍🔥 👍🏽 🇯🇵"] {
            XCTAssertEqual(TypedText.visible(text), text)
        }
    }

    func testALongTextIsCut() {
        let most = String(repeating: "a", count: 200)
        XCTAssertEqual(TypedText.start(of: most), most)
        XCTAssertEqual(TypedText.start(of: most + "b"), most + "…")
        XCTAssertEqual(TypedText.visible(most + "b"), most + "b")
    }
}
