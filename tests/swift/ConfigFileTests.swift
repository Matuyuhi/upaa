import XCTest
@testable import UpaaKit

/// Config.save and Config.restore rewrite the user's own file line by line, so a mistake loses lines they wrote.
final class ConfigFileTests: XCTestCase {
    private var home: URL!
    private var file: URL { home.appendingPathComponent("upaa/config") }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-config-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        // Config.fileURL reads the variable each time.
        setenv("XDG_CONFIG_HOME", home.path, 1)
    }

    override func tearDownWithError() throws {
        unsetenv("XDG_CONFIG_HOME")
        try? FileManager.default.removeItem(at: home)
    }

    private func write(_ lines: [String]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private func lines() throws -> [String] {
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.hasSuffix("\n"), "the file ends with a newline")
        return Array(text.components(separatedBy: "\n").dropLast())
    }

    func testFileURLFollowsTheVariable() {
        XCTAssertEqual(Config.fileURL.path, file.path)
    }

    func testSaveReplacesTheKeyWhereItFirstWasAndKeepsTheRest() throws {
        try write(["# my settings", "font-size = 12", "background = #000000", "  font-size=14  ", "", "mascot = false"])
        try Config.save("font-size", ["16"])
        XCTAssertEqual(try lines(), ["# my settings", "font-size = 16", "background = #000000", "", "mascot = false"])
    }

    func testSaveWithSeveralValuesWritesALineForEach() throws {
        try write(["font-family = Menlo", "font-size = 12", "font-family = Osaka"])
        try Config.save("font-family", ["SF Mono", "Hiragino Sans"])
        XCTAssertEqual(try lines(), ["font-family = SF Mono", "font-family = Hiragino Sans", "font-size = 12"])
    }

    func testSaveWithNoValuesTakesTheKeyOut() throws {
        try write(["link-trusted-domain = github.com", "font-size = 12", "link-trusted-domain = example.com"])
        try Config.save("link-trusted-domain", [])
        XCTAssertEqual(try lines(), ["font-size = 12"])
    }

    func testSaveAddsANewKeyAtTheEnd() throws {
        try write(["font-size = 12"])
        try Config.save("mascot", ["false"])
        XCTAssertEqual(try lines(), ["font-size = 12", "mascot = false"])
    }

    func testSaveLeavesCommentsAndOtherKeysThatStartTheSame() throws {
        try write(["# font-size = 10", "font-size-extra = 1", "font-size = 12"])
        try Config.save("font-size", ["13"])
        XCTAssertEqual(try lines(), ["# font-size = 10", "font-size-extra = 1", "font-size = 13"])
    }

    func testSavePaletteReplacesOnlyThatEntry() throws {
        try write(["palette = 1 = #ff0000", "palette = 2=#00ff00", "palette = 11 = #0000ff", "font-size = 12"])
        try Config.save("palette", ["1=#123456"], entry: 1)
        XCTAssertEqual(try lines(), ["palette = 1=#123456", "palette = 2=#00ff00", "palette = 11 = #0000ff", "font-size = 12"])
    }

    func testSavePaletteAddsAnEntryNotInTheFile() throws {
        try write(["palette = 1 = #ff0000"])
        try Config.save("palette", ["4=#abcdef"], entry: 4)
        XCTAssertEqual(try lines(), ["palette = 1 = #ff0000", "palette = 4=#abcdef"])
    }

    func testSaveMakesTheFileWhenThereIsNone() throws {
        try Config.save("font-size", ["15"])
        XCTAssertEqual(try lines(), ["font-size = 15"])
    }

    func testSaveKeepsAFileWithoutAFinalNewline() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "mascot = false".write(to: file, atomically: true, encoding: .utf8)
        try Config.save("font-size", ["15"])
        XCTAssertEqual(try lines(), ["mascot = false", "font-size = 15"])
    }

    func testSaveWritesThroughALink() throws {
        let real = home.appendingPathComponent("dotfiles/upaa-config")
        try FileManager.default.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "font-size = 12\n".write(to: real, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)
        try Config.save("font-size", ["20"])
        XCTAssertEqual(try String(contentsOf: real, encoding: .utf8), "font-size = 20\n")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: file.path), real.path, "the link stays a link")
    }

    /// The settings are read past a byte that is not UTF-8, such as in a comment from an editor that saves another encoding.
    func testSaveKeepsALineThatIsNotUTF8() throws { // #784
        try write([])
        let comment = Data("# ".utf8) + [0x83, 0x65] + Data("\nmascot = false\n".utf8)
        try (comment + Data("font-size = 12\n".utf8)).write(to: file)
        XCTAssertFalse(Config.load().mascot)
        try Config.save("font-size", ["13"])
        XCTAssertEqual(try Data(contentsOf: file), comment + Data("font-size = 13\n".utf8))
    }

    func testSaveLeavesAFileThatItCannotReadAsItIs() throws { // #784
        try write(["mascot = false"])
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        XCTAssertThrowsError(try Config.save("font-size", ["13"]))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        XCTAssertEqual(try lines(), ["mascot = false"])
    }

    func testRestoreKeepsACopyAndTakesOutOnlyTheKeys() throws {
        let before = ["# colors", "background = #000000", "font-size = 12", "palette = 1 = #ff0000", "mascot = false"]
        try write(before)
        try Config.restore(["background", "palette"])
        XCTAssertEqual(try lines(), ["# colors", "font-size = 12", "mascot = false"])
        let folder = file.deletingLastPathComponent()
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("config.") }
        XCTAssertEqual(backups.count, 1)
        let backup = try XCTUnwrap(backups.first)
        XCTAssertNotNil(backup.range(of: #"^config\.\d{8}-\d{6}\.bak$"#, options: .regularExpression), backup)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(backup), encoding: .utf8),
                       before.joined(separator: "\n") + "\n")
    }

    func testRestoreWithoutAFileMakesNone() throws {
        try Config.restore(["font-size"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
    }

    func testSavedFileReadsBack() throws {
        try write(["mascot = false"])
        try Config.save("font-size", ["18"])
        let config = Config.load()
        XCTAssertEqual(config.fontSize, 18)
        XCTAssertFalse(config.mascot)
        XCTAssertTrue(config.problems.isEmpty, "\(config.problems)")
    }
}
