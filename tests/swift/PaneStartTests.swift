import XCTest
@testable import UpaaKit

final class PaneStartTests: XCTestCase {
    /// A tab set to Deny must not get a command run by naming a pane of a tab set to Allow (#405).
    func testTheTabACommandIsAskedFromSaysWhetherItRuns() {
        XCTAssertEqual(PaneStart.asked(from: "denies", opening: "allows"), "denies")
        XCTAssertEqual(PaneStart.asked(from: "allows", opening: "denies"), "allows")
        XCTAssertEqual(PaneStart.asked(from: nil, opening: "asks"), "asks")
    }

    /// The shell would start in another folder, and the command would run there.
    func testAFolderThatCannotBeEnteredIsAProblem() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? files.removeItem(at: folder)
        }
        let file = folder.appendingPathComponent("file")
        XCTAssertTrue(files.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o700]))
        XCTAssertNil(PaneStart(folder: folder.path, run: "ls").problem)
        XCTAssertNotNil(PaneStart(folder: file.path, run: "ls").problem)
        XCTAssertNotNil(PaneStart(folder: folder.appendingPathComponent("gone").path).problem)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.path)
        XCTAssertNotNil(PaneStart(folder: folder.path, run: "ls").problem)
    }

    /// The terminal would cut it, and the shell would run what is left.
    func testACommandTooLongToTypeIsAProblem() {
        XCTAssertNil(PaneStart(run: String(repeating: "a", count: 1000)).problem)
        XCTAssertNotNil(PaneStart(run: String(repeating: "a", count: 1001)).problem)
        XCTAssertNotNil(PaneStart(run: String(repeating: "あ", count: 334)).problem)
    }
}
