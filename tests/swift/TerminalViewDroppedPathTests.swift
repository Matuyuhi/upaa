import XCTest
@testable import UpaaKit

/// The path of a dropped, pasted or opened file, as it is typed into the shell.
@MainActor
final class TerminalViewDroppedPathTests: XCTestCase {
    func testAnOrdinaryNameIsTypedWithABackslashBeforeWhatTheShellWouldRead() {
        let typed = [
            "/tmp/plain-name_1.txt": "/tmp/plain-name_1.txt",
            "/tmp/two words": "/tmp/two\\ words",
            "/tmp/日本語 のメモ.txt": "/tmp/日本語\\ のメモ.txt",
            // As the file system may give it: the mark is a scalar of its own.
            "/tmp/か\u{3099}": "/tmp/か\u{3099}",
            "/tmp/it's \"it\"": "/tmp/it\\'s\\ \\\"it\\\"",
            "/tmp/copy (1) [2] {3}": "/tmp/copy\\ \\(1\\)\\ \\[2\\]\\ \\{3\\}",
            "/tmp/👨‍👩‍👧 1️⃣": "/tmp/👨‍👩‍👧\\ 1️⃣",
            "/tmp/com~apple~CloudDocs": "/tmp/com\\~apple\\~CloudDocs",
        ]
        for (path, expected) in typed {
            // By scalar, since two strings that look the same are equal.
            XCTAssertEqual(Array(TerminalView.shellEscaped(path).unicodeScalars), Array(expected.unicodeScalars), path)
        }
    }

    func testTheShellReadsItAsOneArgument() throws {
        let paths = [
            "/tmp/plain", "/tmp/two words", "/tmp/日本語", "/tmp/$HOME `id` $(id)", "/tmp/a;b|c&d<e>f", "/tmp/it's \"it\"",
            "/tmp/back\\slash", "/tmp/[a]{b,c}(d)*?!#", "/tmp/tab\there", "/tmp/~user", "/tmp/a^b~c",
            "/tmp/a\nb; c", "/tmp/a\r\nb", "/tmp/a\n", "/tmp/it's\n'b'", "/tmp/a\u{1B}[201~b",
            "/tmp/a \u{301}b", "/tmp/a*\u{FE0F}\u{20E3}b", "/tmp/a>\u{3099}b",
        ]
        for path in paths {
            // Not only /bin/sh, since it is the user's own shell that reads the path. zsh is without the user's startup
            // files, and with the option that has it read the most into a word.
            for (shell, options) in [("/bin/zsh", ["-f", "-o", "extendedglob"]), ("/bin/bash", []), ("/bin/sh", [])] {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: shell)
                process.arguments = options + ["-c", "printf %s " + TerminalView.shellEscaped(path)]
                process.standardOutput = output
                try process.run()
                let read = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                XCTAssertEqual(String(decoding: read, as: UTF8.self), path, shell)
            }
        }
    }
}
