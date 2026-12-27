import XCTest
@testable import UpaaKit

/// What is told as a key in a text. The keys are made up.
final class HiddenKeysTests: XCTestCase {
    private func shown(_ text: String) -> String {
        HiddenKeys.ranges(in: text).reversed().reduce(into: text) { $0.replaceSubrange($1, with: "•") }
    }

    func testWhatLooksLikeAKeyIsHidden() {
        let letters = "Ab3dEf6hIj9kLm2nOp5qRs8tUv1wXy4z"
        for (text, rest) in [
            ("API_KEY=\(letters) を .env に書いて", "API_KEY=• を .env に書いて"),
            ("use sk-ant-api03-\(letters)_\(letters)-AA now", "use • now"),
            ("ghp_\(letters)。", "•。"),
            ("(eyJhbGciOiJIUzI1NiJ9x.\(letters).c2ln)", "(•)"),
            ("id AKIAABCDEFGHIJKLMNOP", "id •"),
            ("wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", "•"),
            (#"{"password": "hunter22"}"#, #"{"password": "•"}"#),
            ("パスワード：ひみつのことば、です", "パスワード：•、です"),
            ("postgres://app:hunter22@db/app", "postgres://app:•@db/app"),
            ("Authorization: Bearer abcdefgh", "Authorization: Bearer •"),
            ("a \(letters) b \(letters)", "a • b •"),
            ("-----BEGIN OPENSSH PRIVATE KEY----- b3Bl bnNz -----END OPENSSH PRIVATE KEY-----",
             "-----BEGIN OPENSSH PRIVATE KEY----- • -----END OPENSSH PRIVATE KEY-----"),
        ] {
            XCTAssertEqual(shown(text), rest, text)
        }
    }

    func testOtherWordsStay() {
        for text in [
            "", "カーソルの点滅が止まらないので直して", "Sources/UpaaKit/Terminal/ConversationSearch.swift:12:5", "past-session-search-2026-12-27",
            "claude/search-past-conversations-42m7pu", "testTheRowsWithEveryWordTypedStay", "the token count", "11111111-1111-4111-8111-111111111111",
            "https://github.com/Matuyuhi/upaa/issues/701", "12345678901234567890123",
        ] {
            XCTAssertEqual(shown(text), text)
        }
    }
}
