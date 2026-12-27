import XCTest
@testable import UpaaKit

/// Reading a file's lines a part at a time.
final class FileLinesTests: XCTestCase {
    private var file: URL!

    override func setUp() {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-lines-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: file)
    }

    /// The lines' lengths: enough to tell them apart, and short to compare when one has MBs.
    private func lengths(of text: String, while goesOn: () -> Bool = { true }) throws -> [Int] {
        try Data(text.utf8).write(to: file)
        var lengths: [Int] = []
        FileLines.read(file, while: goesOn) { lengths.append($0.count) }
        return lengths
    }

    private func line(_ length: Int) -> String { String(repeating: "a", count: length) }

    func testEveryLineIsReadWhereverAPartEnds() throws {
        let part = FileLines.part
        for expected in [[], [0], [3], [0, 0, 2], [part - 2, 5], [part - 1, 5], [part, 5], [part + 1, 5], [4, 3 * part, 5], [100, part - 101, 1]] {
            let text = expected.map { line($0) + "\n" }.joined()
            XCTAssertEqual(try lengths(of: text), expected)
        }
    }

    func testTheLastLineNeedsNoNewline() throws {
        XCTAssertEqual(try lengths(of: "abc\nde"), [3, 2])
    }

    func testALineTooLongIsLeftOutAndNotTheOnesAfterIt() throws {
        let longest = FileLines.longest
        for (long, kept) in [(longest - 1, true), (longest, false), (longest + 1, false), (3 * longest, false)] {
            XCTAssertEqual(try lengths(of: "ab\n" + line(long) + "\nabc\n"), kept ? [2, long, 3] : [2, 3], "\(long)")
        }
        XCTAssertEqual(try lengths(of: "ab\n" + line(2 * longest)), [2], "one that never ends")
    }

    func testItStopsWhenAsked() throws {
        var parts = 2
        let read = try lengths(of: String(repeating: line(FileLines.part - 1) + "\n", count: 10)) {
            parts -= 1
            return parts >= 0
        }
        XCTAssertEqual(read.count, 2)
    }

    func testAFileThatCannotBeReadHasNoLines() {
        for url in [file!, FileManager.default.temporaryDirectory] {
            FileLines.read(url, while: { true }) { _ in XCTFail("a line in \(url.path)") }
        }
    }
}
