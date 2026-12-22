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
            // What shapes a letter or an emoji, where it shapes none.
            ("\u{200d}git\u{200d}hub\u{fe0f}", "<U+200D>git<U+200D>hub<U+FE0F>"),
            ("日\u{200d}本\u{200c}é\u{200d}\u{fe0f}", "日<U+200D>本<U+200C>é<U+200D><U+FE0F>"),
            ("👍\u{200d}rm\u{200d}👍\u{200d}", "👍<U+200D>rm<U+200D>👍<U+200D>"),
            ("👩\u{fe0f}\u{fe0f}\u{200d}\u{200d}", "👩\u{fe0f}<U+FE0F><U+200D><U+200D>"),
            ("日\u{fe0f}本👍\u{e0100}", "日<U+FE0F>本👍<U+E0100>"),
            ("\u{e0041}", "<U+E0041>"),
        ] {
            XCTAssertEqual(TypedText.visible(text), shown)
        }
    }

    func testLettersAndEmojiShowAsTheyAre() {
        // With a kanji's variant, and a joiner in Persian and in Hindi.
        for text in ["日本語 é ü ｶﾞ", "葛\u{e0100}城", "می\u{200c}خواهم", "क\u{94d}\u{200d}ष", "👩‍💻 👩🏽‍💻 ❤️ ❤️‍🔥 👍🏽 🇯🇵"] {
            XCTAssertEqual(TypedText.visible(text), text)
        }
    }

    func testALongTextIsCutAndSaysHowMuchIsLeftOut() {
        let most = String(repeating: "a", count: 200)
        XCTAssertEqual(TypedText.start(of: most), most)
        XCTAssertEqual(TypedText.start(of: most + "bc\r"), most + "…\n" + String(localized: "Characters not shown: \(3)"))
        XCTAssertEqual(TypedText.visible(most + "b"), most + "b")
    }
}
