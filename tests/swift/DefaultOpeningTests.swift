import UniformTypeIdentifiers
import XCTest
@testable import UpaaKit

/// How the Changes panel opens a file when Settings names no editor.
final class DefaultOpeningTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// A file of this name.
    private func file(_ name: String, _ text: String = "text", mode: Int = 0o644) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try text.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
        return file
    }

    func testAFileOpensInItsApp() throws {
        for name in ["note.txt", "main.swift", "page.html", "picture.png", "paper.pdf", "README"] {
            XCTAssertEqual(DefaultOpening(try file(name)), .app, name)
        }
    }

    func testAFileItsAppWouldRunOpensAsText() throws {
        for name in ["tool", "tool.command", "tool.tool"] {
            XCTAssertEqual(DefaultOpening(try file(name, "#!/bin/sh\n", mode: 0o755)), .text, name)
        }
        XCTAssertEqual(DefaultOpening(try file("window.terminal")), .text)
    }

    func testAScriptOpensInAnEditorAndNothingInATerminal() {
        let cases: [(UTType, Bool, Bool, DefaultOpening)] = [
            (.shellScript, false, true, .app),
            (.shellScript, true, true, .text),
            (.pythonScript, false, false, .text),
            (.plainText, false, true, .app),
            (.pdf, false, false, .app),
            (.propertyList, true, true, .text),
        ]
        for (type, isTerminal, isTextEditor, opening) in cases {
            XCTAssertEqual(DefaultOpening(type, isTerminal: isTerminal, isTextEditor: isTextEditor), opening,
                           "\(type) terminal: \(isTerminal) editor: \(isTextEditor)")
        }
    }

    func testAFileThatPointsElsewhereOpensAsText() throws {
        for name in ["page.webloc", "place.inetloc", "page.url"] {
            XCTAssertEqual(DefaultOpening(try file(name)), .text, name)
        }
        let alias = folder.appendingPathComponent("alias")
        try URL.writeBookmarkData(try file("note.txt").bookmarkData(options: .suitableForBookmarkFile), to: alias)
        XCTAssertEqual(DefaultOpening(alias), .text)
    }

    func testASymbolicLinkOpensAsWhatItPointsTo() throws {
        let link = folder.appendingPathComponent("note.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: try file("tool.command", "#!/bin/sh\n", mode: 0o755))
        XCTAssertEqual(DefaultOpening(link), .text)
    }

    func testAPackageShowsInFinder() throws {
        let package = folder.appendingPathComponent("Tool.app")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        XCTAssertEqual(DefaultOpening(package), .finder)
    }
}
