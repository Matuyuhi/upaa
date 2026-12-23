import XCTest
@testable import UpaaKit

/// What upaa list prints.
@MainActor
final class RemoteControlListTests: XCTestCase {
    /// Some programs end a line at more characters than \n.
    func testAPaneIsOneLineWhateverItsFolderIsCalled() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString)-a\tb\nc\u{b}d\u{85}e\u{2028}f\u{2029}g")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let window = try WindowOfNumberedPanes()
        XCTAssertNotNil(window.tabs.openTab(after: window[1], in: folder.path))

        let lines = RemoteControl.list([window.tabs]).split(whereSeparator: \.isNewline)
        XCTAssertEqual(lines.count, 2, "\(lines)")
        let fields = try XCTUnwrap(lines.last).split(separator: "\t", omittingEmptySubsequences: false)
        XCTAssertEqual(fields.count, 9, "\(fields)")
        XCTAssertTrue(fields[4].hasSuffix("-a b c d e f g"), "\(fields[4])")
    }
}
