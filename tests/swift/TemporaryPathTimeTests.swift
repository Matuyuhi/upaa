import XCTest
@testable import UpaaKit

/// Temporary, for #811: how long looking for a link under the pointer takes.
final class TemporaryPathTimeTests: XCTestCase {
    func testTime() {
        let long = "テストは" + (1...12).map { "tests/swift/File\($0)Tests.swiftに、" }.joined() + "あります"
        let words = ["word": "sentence", "gone": "docs/gone.md.", "line": "Sources/Gone.swift:12:5:", "long": long]
        for (name, word) in words {
            let at = word.utf8.count / 2 / 3 * 3
            let start = Date()
            for _ in 0..<1_000 { _ = PrintedLink(in: word, at: at) { [NSTemporaryDirectory(), NSHomeDirectory()] } }
            print("TIME \(name) \(Date().timeIntervalSince(start) * 1_000) us each, \(FilePlace.written(in: word, at: word.utf8.index(word.startIndex, offsetBy: at)).count) places")
        }
    }
}
