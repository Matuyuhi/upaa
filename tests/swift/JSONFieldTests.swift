import XCTest
@testable import UpaaKit

/// A field found in a part of a transcript, which can start and end in the middle of a line.
final class JSONFieldTests: XCTestCase {
    private let field = JSONField("cwd")

    func testTheFirstAndTheLastStringOfTheField() {
        for (text, first, last) in [
            (#"{"cwd":"/a"}"#, "/a", "/a"),
            (#"{"cwd":"/a"}"# + "\n" + #"{"other":"/x"}"# + "\n" + #"{"cwd":"/b","cwd":"/c"}"#, "/a", "/c"),
            // Quotes, a backslash at the end, a line break, and letters written both ways.
            (#"{"cwd":"\"a\"\\"}{"cwd":"b\n\u65e5本"}"#, #""a"\"#, "b\n日本"),
            (#"{"cwd":""}"#, "", ""),
            // Cut off at the end: the last whole one is the last.
            (#"{"cwd":"/a"}{"cwd":"/b"}{"cwd":"/hal"#, "/a", "/b"),
            (#"{"cwd":"/a"}{"cwd":"/b\"#, "/a", "/a"),
            // Cut off at the start.
            (#"wd":"/z"}{"cwd":"/a"}"#, "/a", "/a"),
            // In a message's own text it is no field.
            (#"{"text":"{\"cwd\":\"/no\"}","cwd":"/a"}"#, "/a", "/a"),
        ] as [(String, String, String)] {
            XCTAssertEqual(field.first(in: Data(text.utf8)), first, text)
            XCTAssertEqual(field.last(in: Data(text.utf8)), last, text)
        }
    }

    func testNoWholeStringIsNone() {
        for text in ["", #"{"cwd":"#, #"{"cwd":""#, #"{"cwd":"/hal"#, #"{"cwd":"/a\""#, #"{"cwd":1}"#, #"{"cwd": "/a"}"#, #"{"cwd":"\x"}"#] {
            XCTAssertNil(field.first(in: Data(text.utf8)), text)
            XCTAssertNil(field.last(in: Data(text.utf8)), text)
        }
    }

    func testBytesThatAreNoTextDoNotHideTheRest() {
        let cut = Data([0x97, 0xa5]) + Data(#"{"cwd":"/a"#.utf8) + Data([0xff]) + Data(#""}"#.utf8)
        XCTAssertEqual(field.first(in: cut), "/a\u{fffd}")
        // A part of other data, whose places do not start at 0.
        XCTAssertEqual(field.last(in: cut.dropFirst(2)), "/a\u{fffd}")
    }
}
