import CUpaaCore
import XCTest
@testable import UpaaKit

/// The link under the pointer in a session's screen.
@MainActor
final class TerminalSessionLinkTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try "text".write(to: folder.appendingPathComponent("Sources/main.swift"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// The middle of a cell of 10 by 20 pixels.
    private func pointer(column: Int, row: Int, cols: Int) -> UpaaPointer {
        var pointer = UpaaPointer()
        (pointer.cell_width, pointer.cell_height) = (10, 20)
        (pointer.cols, pointer.rows) = (UInt32(cols), 24)
        (pointer.x, pointer.y) = (Double(column * 10 + 5), Double(row * 20 + 10))
        (pointer.screen_width, pointer.screen_height) = (UInt32(cols * 10), 480)
        return pointer
    }

    func testAPlaceThatWrapsIsOneLinkWithItsUnderline() throws {
        let session = try TerminalSession(cols: 20, rows: 24, command: "echo 'see Sources/main.swift:12:5: error'; echo ready; read _")
        XCTAssertTrue(session.waitForText("ready"))
        for (column, row) in [(6, 0), (2, 1)] {
            let link = session.link(at: pointer(column: column, row: row, cols: 20)) { [folder.path] }
            guard case .place(let place, let file)? = link else { return XCTFail("no place at \(column), \(row)") }
            XCTAssertEqual(place, FilePlace(text: "Sources/main.swift:12:5", path: "Sources/main.swift", line: 12))
            XCTAssertEqual(file, folder.appendingPathComponent("Sources/main.swift").standardizedFileURL)
        }
        let under = session.underlineLink(at: pointer(column: 6, row: 0, cols: 20)) { [folder.path] }
        XCTAssertTrue(under.link != nil && under.changed)
        // The word before it.
        let before = session.underlineLink(at: pointer(column: 1, row: 0, cols: 20)) { [folder.path] }
        XCTAssertTrue(before.link == nil && before.changed)
    }

    func testAPathThatSSHShowsIsNotThisMacs() throws {
        let session = try TerminalSession(cols: 200, rows: 24, command: "/bin/sh")
        let path = folder.appendingPathComponent("Sources/main.swift").path
        // The screen ends with the path, so that what the shell echoed of the command does not count.
        session.write("clear; echo \(path):12; (exec -a ssh sleep 600)\n")
        let shown = expectation(for: NSPredicate { _, _ in
            session.running == "ssh" && session.plainText().hasPrefix(path)
        }, evaluatedWith: nil)
        wait(for: [shown], timeout: 5)
        XCTAssertNil(session.link(at: pointer(column: 1, row: 0, cols: 200)) { [folder.path] })
    }
}
