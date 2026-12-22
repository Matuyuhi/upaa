import XCTest
@testable import UpaaKit

/// A session with a program of its own on a terminal.
final class TerminalSessionTests: XCTestCase {
    /// How long the program may take to do what is waited for.
    private static let limit: TimeInterval = 5

    /// Waits until the file has something in it, and gives it.
    private func content(of file: URL) -> String? {
        let deadline = Date().addingTimeInterval(Self.limit)
        while Date() < deadline {
            if let text = try? String(contentsOf: file, encoding: .utf8), !text.isEmpty { return text }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return nil
    }

    /// Claude Code takes a long text for a paste together with a Return that comes with it, and does not send it (#405).
    func testSubmitPressesReturnApartFromTheText() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["ready", "first", "second"].map(folder.appendingPathComponent)
        // Reads each key as it comes, as Claude Code does. What came together is one read.
        let read = "dd bs=4096 count=1 2> /dev/null"
        let session = try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: """
            stty raw -echo; echo ready > '\(files[0].path)'; \(read) > '\(files[1].path)'; \(read) > '\(files[2].path)'
            """))
        XCTAssertNotNil(content(of: files[0]))
        let done = expectation(description: "Return was pressed")
        session.submit("fix the build") { done.fulfill() }
        XCTAssertEqual(content(of: files[1]), "fix the build")
        XCTAssertEqual(content(of: files[2]), "\r")
        wait(for: [done], timeout: Self.limit)
    }
}
