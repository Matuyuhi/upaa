import XCTest
@testable import UpaaKit

/// Which lines of a transcript can have the words looked for, told before they are decoded.
final class RawWordsTests: XCTestCase {
    private func canBe(_ words: String, _ line: String) -> Bool {
        Array(line.utf8).withUnsafeBytes(RawWords(words.split(separator: " ").map(String.init)).canBe)
    }

    /// The text of one line of JSON, as it is decoded.
    private func text(_ line: String) throws -> String {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(#""\#(line)""#.utf8), options: .fragmentsAllowed) as? String, line)
    }

    func testALineWithoutEveryWordNeedsNoDecoding() throws {
        for (words, line) in [
            ("cursor", ""), ("cursor", "curso"), ("cursor", "the cur sor"), ("cursor blinks", "the cursor stops"),
            ("カーソル", "カーソ"), ("カーソル", "かーそる、ｶｰｿﾙ"), ("変換", "変えて、換える"), ("か", "が"),
            ("cursor", "a “quoted” word → next…\\n\\t\\\"x\\\" ✅ 🎉 １２、日本語"),
        ] {
            XCTAssertFalse(canBe(words, line), "\(words) in \(line)")
            XCTAssertFalse(SearchWords(words).all(in: try text(line)), "\(words) in \(line)")
        }
    }

    func testALineWhoseTextHasTheWordsIsDecoded() throws {
        for (words, line) in [
            ("cursor", "cursor"), ("cursor", "The CURSOR"), ("CuRsOr key", "a KEY, a cursor"), ("カーソルkey", "このカーソルKEYを"),
            ("変換", "日本語の変換"), ("a/b", #"a\/b"#), ("カー", #"\u30ab\u30fc"#), ("x", #"\u0058"#),
            // Another character that a search takes for the one typed.
            ("が", "か\u{3099}"), ("ぱ", "は\u{309A}"), ("か\u{3099}", "が"), ("神", "\u{FA19}"), ("é", "e\u{301}"), ("e\u{301}", "É"),
            ("k", "\u{212A}"), ("s", "ſ"), ("ss", "ß"), ("fi", "ﬁ"), (";", "\u{37E}"), ("я", "Я"), ("ａ", "Ａ"), ("〈", "\u{2329}"),
            (#"""#, #"\""#), (#"\"#, #"\\"#),
        ] {
            XCTAssertTrue(SearchWords(words).all(in: try text(line)), "\(words) in \(line)")
            XCTAssertTrue(canBe(words, line), "\(words) in \(line)")
        }
    }

    /// What Claude Code put in is taken out with its tags, which can join a word.
    func testALineWithAClosingTagIsDecoded() {
        XCTAssertTrue(canBe("cursor", "cur<system-reminder>a</system-reminder>sor"))
    }

    /// The characters that do not have a line decoded must not match what they are not, whatever this macOS does. Many are in
    /// one text, since a search for each in each would take minutes.
    func testNoCharacterThatIsPassedOverIsTakenForAnother() {
        let passed = (UInt32(0x80) ... 0x2FFFF).compactMap { Unicode.Scalar($0) }
            .filter { $0.properties.generalCategory != .unassigned }.map { String(Character($0)) }.filter { !canBe("q", $0) }
        XCTAssertGreaterThan(passed.count, 20_000)
        let all = passed.joined(separator: " ")
        for word in (UInt8(0x21) ... 0x7E).map({ String(Character(Unicode.Scalar($0))) }) + ["ss", "ff", "fi", "fl", "st", "ij", "dz", "lj", "nj"] {
            XCTAssertFalse(SearchWords(word).all(in: all), word)
        }
        // Nor is one passed over between two letters.
        XCTAssertFalse(SearchWords("ab").all(in: passed.map { "a\($0)b" }.joined(separator: " ")))
        // Nor is one a kana or kanji that is typed. For the kanji, by the form that a search compares.
        let typed = passed.filter { !canBe($0, "q") }, others = Set(passed).subtracting(typed)
        XCTAssertGreaterThan(typed.count, 20_000)
        let text = others.joined(separator: " ")
        for kana in typed where kana < "\u{4E00}" { XCTAssertFalse(SearchWords(kana).all(in: text), kana) }
        let form = { (text: String) in text.folding(options: .caseInsensitive, locale: .current).decomposedStringWithCanonicalMapping }
        XCTAssertEqual(Set(typed.map(form)).intersection(others.map(form)), [])
        // Nor is one taken for another of those that are typed.
        XCTAssertEqual(Set(typed.map(form)).count, typed.count)
    }
}
