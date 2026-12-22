import XCTest
@testable import UpaaKit

/// Where a file about to run came from.
final class URLQuarantineTests: XCTestCase {
    func testOnlyADownloadCameFromTheInternet() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "#!/bin/sh\n".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertFalse(file.cameFromTheInternet)

        for (mark, came) in [
            ("0083;00000000;Safari;", true),
            ("0081;00000000;Chrome;", true),
            // Saved by an app in the sandbox.
            ("0082;00000000;TextEdit;", false),
        ] {
            XCTAssertEqual(setxattr(file.path, "com.apple.quarantine", mark, mark.utf8.count, 0, 0), 0)
            XCTAssertEqual(file.cameFromTheInternet, came, mark)
        }
        XCTAssertFalse(file.appendingPathExtension("missing").cameFromTheInternet)
    }
}
