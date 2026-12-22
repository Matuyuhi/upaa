import XCTest
@testable import UpaaKit

/// How the app opens a file when Settings names no editor.
final class EditorTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// Whether the default app for a file of this name would run it.
    private func runs(_ name: String, _ text: String, mode: Int = 0o644) throws -> Bool {
        let file = folder.appendingPathComponent(name)
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
        return Editor.runs(file)
    }

    func testAFileItsAppWouldRunIsTold() throws {
        let link = #"<plist version="1.0"><dict><key>URL</key><string>https://example.com</string></dict></plist>"#
        XCTAssertTrue(try runs("tool", "#!/bin/sh\n", mode: 0o755))
        XCTAssertTrue(try runs("tool.command", "#!/bin/sh\n", mode: 0o755))
        XCTAssertTrue(try runs("window.terminal", link))
        XCTAssertTrue(try runs("page.webloc", link))
        XCTAssertTrue(try runs("place.inetloc", link))
    }

    func testAFileItsAppShowsIsNot() throws {
        for name in ["note.txt", "main.swift", "page.html", "picture.png", "paper.pdf", "README"] {
            XCTAssertFalse(try runs(name, "text"), name)
        }
    }
}
