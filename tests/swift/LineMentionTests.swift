import XCTest
@testable import UpaaKit

/// What goes into Claude Code's input for a line of a diff.
@MainActor
final class LineMentionTests: XCTestCase {
    private func text(_ line: String, file: String = "src/a.swift", root: String = "/work/repo", past: Bool = false,
                      in folder: String = "/work/repo") -> String {
        LineMention(line: DiffLine(text: Substring(line), file: file, line: 12), root: root, isPast: past).text(in: folder)
    }

    func testALineOfTheFileGoesAsItsPathAndNumber() {
        for line in ["+let a = 1", " let a = 1", ""] { XCTAssertEqual(text(line), " @src/a.swift#L12 ", line) }
    }

    func testThePathStartsFromTheFolderClaudeCodeWorksIn() {
        let paths = [
            "/work/repo": "src/a.swift", "/work/repo/src": "a.swift", "/work/repo/docs/en": "../../src/a.swift",
            "/work": "repo/src/a.swift", "/work/repository": "../repo/src/a.swift", "/": "work/repo/src/a.swift",
        ]
        for (folder, path) in paths { XCTAssertEqual(text("+", in: folder), " @\(path)#L12 ", folder) }
    }

    func testAFolderReachedThroughASymbolicLinkIsTheSameFolder() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        let repository = folder.appendingPathComponent("repo"), link = folder.appendingPathComponent("link")
        try files.createDirectory(at: repository, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: link, withDestinationURL: repository)
        XCTAssertEqual(text("+", root: repository.path, in: link.path), " @src/a.swift#L12 ")
        XCTAssertEqual(text("+", root: link.path, in: repository.path), " @src/a.swift#L12 ")
    }

    func testAPathWithASpaceIsInQuotesWithItsNumber() {
        // The last two have the spaces of Japanese and of macOS's names for screenshots.
        for file in ["two words.swift", "a folder/b", "メモ\u{3000}1.txt", "9.41\u{202F}AM.png"] {
            XCTAssertEqual(text("+", file: file), " @\"\(file)#L12\" ")
        }
        for file in ["日本語.txt", "[id].ts", "(group)/it's.ts", "a@b,c;d.ts"] {
            XCTAssertEqual(text("+", file: file), " @\(file)#L12 ")
        }
    }

    func testALineThatMayNotBeInTheFileGoesWithItsText() {
        let texts: [(line: String, past: Bool, text: String)] = [
            ("-  let inset = 10", false, "`- let inset = 10` "), ("-\t\tkey:\tvalue ", false, "`- key: value` "),
            ("-", false, "`-` "), ("-gone", true, "`- gone` "), ("+  let inset = 12", true, "`+ let inset = 12` "),
            ("   }", true, "`}` "), (" ", true, ""), ("", true, ""),
        ]
        for (line, past, expected) in texts { XCTAssertEqual(text(line, past: past), " @src/a.swift#L12 " + expected, line) }
    }

    func testALongTextIsCut() {
        let most = String(repeating: "あ", count: 200)
        XCTAssertEqual(text("-" + most), " @src/a.swift#L12 `- \(most)` ")
        XCTAssertEqual(text("-" + most + "い"), " @src/a.swift#L12 `- \(most)…` ")
    }

    /// Claude Code reads a file for each @ after a space or a full-width character, wherever in the message it is, but not
    /// inside quotes.
    func testNoOtherFileIsNamed() {
        XCTAssertEqual(text("-@Makefile @~/notes a@b.c (@d)"), #" @src/a.swift#L12 `- \@Makefile \@~/notes a@b.c (@d)` "#)
        XCTAssertEqual(text("-、@Makefile"), " @src/a.swift#L12 `- 、\\@Makefile` ")
        XCTAssertEqual(text("+", file: "icon @2x.png"), #" @"icon @2x.png#L12" "#)
        // A quote in the name.
        XCTAssertEqual(text("+", file: "q\" @~/notes b"), " \\@\"q\" \\@~/notes b#L12\" ")
        XCTAssertEqual(text("+", file: "\"notes\""), " \\@\"notes\"#L12 ")
    }

    func testWhatWouldRunSomethingOrNotBeSeenIsWrittenOut() throws {
        let mention = text("-a\r\u{1B}[201~\u{202E}b", file: "c\r\n\u{1B}[201~\u{3}d")
        XCTAssertEqual(mention, " @\"c^M^J^[[201~^Cd#L12\" `- a^M^[[201~<U+202E>b` ")
        // Into a program that does not ask for pastes to be marked, where a line break would be a Return.
        let session = try TerminalSession(cols: 80, rows: 24, command: "exec sleep 600")
        XCTAssertEqual(session.paste(mention, allowUnsafe: false), .pasted, "no question before it")
    }
}
