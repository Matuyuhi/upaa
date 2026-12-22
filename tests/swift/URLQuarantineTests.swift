import XCTest
@testable import UpaaKit

/// Where a file about to run came from.
final class URLQuarantineTests: XCTestCase {
    func testOnlyADownloadIsOne() {
        for (mark, isDownload) in [
            ("0083;00000000;Safari;", true),
            ("0081;00000000;Chrome;", true),
            // Saved by an app in the sandbox.
            ("0082;00000000;TextEdit;", false),
            // Cut off, and broken.
            ("0081", true),
            ("", false),
            (";", false),
            ("zz;00000000;Safari;", false),
            ("-1;00000000;Safari;", false),
            ("ffffffffffffffffff;00000000;Safari;", false),
        ] {
            XCTAssertEqual(URL.isDownload(quarantine: mark), isDownload, mark)
        }
    }

    func testTheMarkIsReadFromTheFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try "#!/bin/sh\n".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertFalse(file.cameFromTheInternet)

        let mark = "0083;00000000;Safari;"
        XCTAssertEqual(setxattr(file.path, "com.apple.quarantine", mark, mark.utf8.count, 0, 0), 0)
        XCTAssertTrue(file.cameFromTheInternet)
        XCTAssertFalse(file.appendingPathExtension("missing").cameFromTheInternet)
    }
}
