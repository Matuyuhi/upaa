import XCTest
@testable import UpaaKit

/// The line that shows where a conversation has the words.
final class FoundPlaceTests: XCTestCase {
    /// The line with the words found in brackets.
    private func line(_ typed: String, in message: String) throws -> String {
        let place = try XCTUnwrap(FoundPlace(of: SearchWords(typed), in: message, others: 0), message)
        return place.words.reversed().reduce(into: place.text) { text, word in
            let range = Range(word, in: text)!
            text.replaceSubrange(range, with: "[\(text[range])]")
        }
    }

    func testTheLineIsAroundTheFirstPlace() throws {
        for (typed, message, expected) in [
            ("カーソル", "カーソルの色", "[カーソル]の色"),
            ("カーソル", "入力を待つあいだ、カーソルの点滅が止まらないので、カーソルを直して", "入力を待つあいだ、[カーソル]の点滅が止まらないので、[カーソル]を直して"),
            ("cursor", "0123456789 1234567890 the Cursor\n\n  blinks", "…234567890 the [Cursor] blinks"),
            ("diff the", "Show the diff", "Show [the] [diff]"),
            // In a word of several, only the letters typed.
            ("👨‍👩‍👧", "a👨‍👩‍👧b", "a[👨‍👩‍👧]b"),
        ] {
            XCTAssertEqual(try line(typed, in: message), expected)
        }
    }

    func testAKeyIsHiddenWhereverTheLineIsCut() throws {
        let key = "sk-ant-api03-" + String(repeating: "Ab3dEf6hIj9k", count: 9)
        let hidden = String(repeating: "•", count: 12)
        for (typed, message, expected) in [
            ("API_KEY", "API_KEY=\(key) を .env に書いて", "[API_KEY]=\(hidden) を .env に書いて"),
            // The key ends within what comes before the word, starts within it, and has the word in it.
            ("を", "まず、API_KEY=\(key) を書いて", "…\(hidden) [を]書いて"),
            ("ant", "a \(key) b", "a \(hidden) b"),
        ] {
            XCTAssertEqual(try line(typed, in: message), expected)
        }
        // One of which only the start is near the word.
        let far = String(repeating: "word ", count: 30) + key
        XCTAssertFalse(try line("word", in: far + key + key).contains("sk-ant"))
    }

    /// Its lines have slashes, so a piece of one does not look like a key.
    func testNoPieceOfAPrivateKeyShows() throws {
        let key = [String](repeating: "Ab3dEf/6hIj9kLm2nOp+5qRs8tUv/1wXy4zAb3dEf6hIj9kLm/2nOp5qRs8tUv1w", count: 9)
        let hidden = String(repeating: "•", count: 12)
        let lines = key.joined(separator: "\n")
        XCTAssertEqual(try line("deploy", in: "my deploy key:\n-----BEGIN PRIVATE KEY-----\n\(lines)\nAb3dEf/6h=\n-----END PRIVATE KEY-----"),
                       "my [deploy] key: -----BEGIN PRIVATE KEY----- \(hidden)")
        // Without its first line, and with the message going on past what is looked at, after the word and before it.
        XCTAssertEqual(try line("deploy", in: "the deploy\n\(lines)"), "the [deploy] " + [String](repeating: hidden, count: 6).joined(separator: " "))
        XCTAssertEqual(try line("deploy", in: "\(lines)\n" + String(repeating: " ", count: 390) + "deploy"), "…[deploy]")
    }

    func testAMessageWithoutTheWordsHasNoPlace() {
        XCTAssertNil(FoundPlace(of: SearchWords("a"), in: "", others: 0))
        XCTAssertNil(FoundPlace(of: SearchWords("a"), in: "b", others: 0))
    }
}
