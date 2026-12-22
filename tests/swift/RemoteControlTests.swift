import XCTest
@testable import UpaaKit

final class RemoteControlTests: XCTestCase {
    /// An escape sequence loses what makes it one (#405).
    func testANotificationIsOneLineOfWhatCanBeRead() {
        let longest = String(repeating: "あ", count: 500)
        for (text, shown) in [
            ("The build is done", "The build is done"),
            ("Build\r\ndone\n", "Build done"),
            ("one\u{2028}two", "one two"),
            ("\u{1b}]0;title\u{7}done", "]0;title done"),
            (longest, longest),
            (longest + "い", longest),
            (" \n ", ""),
            ("", ""),
        ] {
            XCTAssertEqual(RemoteControl.notice(text), shown)
        }
    }
}
