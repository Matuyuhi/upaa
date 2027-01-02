import XCTest
@testable import UpaaKit

/// The paths that programs print, with a line (#682) or alone (#811), also after @ and with #L<line> (#816) or a heading
/// (#820), and the files they are for.
final class FilePlaceTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa places \(UUID().uuidString)")
        for name in ["main.swift", "Makefile", "app/[id]/page.tsx", "app/(auth)/page.tsx", "日本語.md", "package/index.js", "other/only.js",
                     "main#1.swift"] {
            let file = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "text".write(to: file, atomically: true, encoding: .utf8)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// The first place in the word with a file, as the part of the word it takes, the file from the folder, and the line, if
    /// any; with the pointer on the part if one is given.
    private func found(_ word: String, on part: String? = nil, in folders: [URL]? = nil) -> String? {
        let folders = (folders ?? [folder]).map(\.path)
        let root = folder.standardizedFileURL.path + "/"
        return FilePlace.written(in: word, at: part.map { word.range(of: $0)!.lowerBound }).lazy.compactMap { place in
            place.file(in: folders).map {
                "\(place.text) \($0.path.replacingOccurrences(of: root, with: ""))" + (place.line.map { " \($0)" } ?? "")
            }
        }.first
    }

    func testAPathWithALineIsFoundHoweverProgramsWriteIt() {
        let link = folder.appendingPathComponent("main.swift").absoluteString
        let words = [
            "main.swift:3": "main.swift:3 main.swift 3",
            "./package/../main.swift:3": "./package/../main.swift:3 main.swift 3",
            "\(folder.path)/main.swift:3:5:": "\(folder.path)/main.swift:3:5 main.swift 3",
            // grep -n, with the line's text right after, and one that starts with a number.
            "main.swift:3:import": "main.swift:3 main.swift 3",
            "main.swift:3:8px": "main.swift:3 main.swift 3",
            "main.swift:3-12": "main.swift:3-12 main.swift 3",
            "Makefile:3.": "Makefile:3 Makefile 3",
            "(package/index.js:3:5)": "package/index.js:3:5 package/index.js 3",
            "Update(main.swift:3)": "main.swift:3 main.swift 3",
            "app/[id]/page.tsx:3": "app/[id]/page.tsx:3 app/[id]/page.tsx 3",
            "(app/(auth)/page.tsx:3)": "app/(auth)/page.tsx:3 app/(auth)/page.tsx 3",
            "エラーはmain.swift:3です": "main.swift:3 main.swift 3",
            "「日本語.md:3」": "日本語.md:3 日本語.md 3",
            // Kotlin and Node.js, with the folder's spaces as %20.
            "\(link):3:5": "\(link):3:5 main.swift 3",
            "file://localhost\(link.dropFirst("file://".count)):3": "file://localhost\(link.dropFirst("file://".count)):3 main.swift 3",
            "gone.swift:1,main.swift:3": "main.swift:3 main.swift 3",
            // As GitHub writes a line in an address, with a column and the last line of several, and as GitLab does.
            "main.swift#L3": "main.swift#L3 main.swift 3",
            "main.swift#L3C5": "main.swift#L3C5 main.swift 3",
            "main.swift#L3-L12": "main.swift#L3-L12 main.swift 3",
            "main.swift#L3C5-L12C8.": "main.swift#L3C5-L12C8 main.swift 3",
            "main.swift#L3-12": "main.swift#L3-12 main.swift 3",
            "(package/index.js#L3)": "package/index.js#L3 package/index.js 3",
            "gone.swift#L1,main.swift#L3": "main.swift#L3 main.swift 3",
            // After the mark of a mention, which is no part of the name.
            "@main.swift:3": "main.swift:3 main.swift 3",
            "@main.swift#L3": "main.swift#L3 main.swift 3",
            "(@package/index.js:3)": "package/index.js:3 package/index.js 3",
            "読むのは@main.swift#L3です": "main.swift#L3 main.swift 3",
        ]
        for (word, expected) in words { XCTAssertEqual(found(word), expected, word) }
    }

    func testWhatIsNoLineOfAFileIsNotFound() {
        let words = [
            "", ":", ":3", "main.swift", "main.swift:", "main.swift:x", "main.swift:0", "main.swift:3px",
            "main.swift:99999999999999999999", "12:30", "12:30:05", "localhost:8080", "gone.swift:3", "old/main.swift:3",
            // A folder, and a file that never ends.
            "package:3", "/dev/zero:3",
            // Other computers', by names that this Mac does not have.
            "file://example.com\(folder.path)/main.swift:3", "me@example.com:\(folder.path)/main.swift:3",
            // No line after #, and a mark of a mention inside a word or after another.
            "#L3", "main.swift#L", "main.swift#3", "main.swift#l3", "main.swift#L0", "main.swift#L3px", "main.swift#L3C",
            "main.swift#LC3", "main.swift#L99999999999999999999", "gone.swift#L3", "me@main.swift:3", "@@main.swift#L3",
        ]
        for word in words { XCTAssertNil(found(word), word) }
    }

    func testAPathAloneIsFoundUnderThePointer() {
        let link = folder.appendingPathComponent("main.swift").absoluteString
        let words = [
            "main.swift": "main.swift main.swift",
            "./Makefile": "./Makefile Makefile",
            "\(folder.path)/main.swift": "\(folder.path)/main.swift main.swift",
            "\(link).": "\(link) main.swift",
            "main.swift.": "main.swift main.swift",
            "main.swift...": "main.swift main.swift",
            "main.swift's": "main.swift main.swift",
            "**main.swift**:": "main.swift main.swift",
            "(gone.swift,main.swift)": "main.swift main.swift",
            "Update(main.swift)": "main.swift main.swift",
            "main.swift(3,5):": "main.swift main.swift",
            "main.swiftです。": "main.swift main.swift",
            "これはmain.swift、あれはgone.swift": "main.swift main.swift",
            "「日本語.md」": "日本語.md 日本語.md",
            "app/[id]/page.tsx": "app/[id]/page.tsx app/[id]/page.tsx",
            "(app/(auth)/page.tsx)": "app/(auth)/page.tsx app/(auth)/page.tsx",
            // With a line, that comes first; what is no line is left out.
            "main.swift:3": "main.swift:3 main.swift 3",
            "main.swift:0": "main.swift main.swift",
            "main.swift:3px": "main.swift main.swift",
            "main.swift#L3": "main.swift#L3 main.swift 3",
            // After the mark of a mention.
            "@main.swift": "main.swift main.swift",
            "@./Makefile": "./Makefile Makefile",
            "(@main.swift)": "main.swift main.swift",
            "詳しくは@main.swiftに": "main.swift main.swift",
            "@\(folder.path)/main.swift.": "\(folder.path)/main.swift main.swift",
            // With a heading in the file after it, or what is no line after #. A name with # in it comes first.
            "main.swift#install": "main.swift#install main.swift",
            "main.swift#": "main.swift# main.swift",
            "(@main.swift#how-to-test).": "main.swift#how-to-test main.swift",
            "main.swift#L0": "main.swift#L0 main.swift",
            "main.swift#v1.2#more": "main.swift#v1.2 main.swift",
            "「日本語.md#見出し」": "日本語.md#見出し 日本語.md",
            "main#1.swift#install": "main#1.swift#install main#1.swift",
            // A heading with both ASCII and other text, which does not end it as it ends a name.
            "main.swift#API仕様": "main.swift#API仕様 main.swift",
            "main.swift#2-使い方、": "main.swift#2-使い方 main.swift",
        ]
        for (word, expected) in words {
            let name = ["main", "Make", "page", "本"].first(where: word.contains)!
            XCTAssertEqual(found(word, on: name), expected, word)
        }
    }

    func testWhatIsNoFileOrHasNeitherFolderNorExtensionIsNoPathAlone() {
        // The names of files and of a folder that are there, as words.
        let words = [
            "Makefile", "makefile", "(Makefile)", "package", "package/", "Makefile.", "main.swift2", "old/main.swift",
            // The mark of a mention does not make a name a file's.
            "@Makefile", "@package/",
            // Nor does a heading after it, and a heading has no file before it that is not there.
            "Makefile#build", "gone.swift#install",
        ]
        for word in words {
            XCTAssertNil(found(word, on: String(word.first { $0.isLetter }!)), word)
        }
        XCTAssertNil(found("Update(main.swift)", on: "Update"))
        // The mark of a mention inside a word, or after another, starts no path.
        for word in ["me@main.swift", "@@main.swift"] { XCTAssertNil(found(word, on: "main"), word) }
        XCTAssertNil(found("main.swift,", on: ","))
        // After a heading that has ended.
        XCTAssertNil(found("main.swift#install,next", on: "next"))
        XCTAssertNil(found("me@example.com:\(folder.path)/main.swift", on: "main"))
    }

    func testAPathIsFoundUnderAPointerOnItsHeading() {
        let words = [
            "main.swift#install.": "main.swift#install main.swift",
            "(@package/index.js#install)": "package/index.js#install package/index.js",
            "「日本語.md#install」": "日本語.md#install 日本語.md",
            "main#1.swift#install": "main#1.swift#install main#1.swift",
            // A heading ends where a path alone would, and at the mark of the next one.
            "main.swift#install:3": "main.swift#install main.swift",
            "main.swift#install#L3px": "main.swift#install main.swift",
        ]
        for (word, expected) in words { XCTAssertEqual(found(word, on: "install"), expected, word) }
        XCTAssertEqual(found("main.swift#install", on: "#"), "main.swift#install main.swift")
        XCTAssertEqual(found("「日本語.md#見出し」", on: "出"), "日本語.md#見出し 日本語.md")
        XCTAssertEqual(found("main.swift#macos-での確認。", on: "確認"), "main.swift#macos-での確認 main.swift")
    }

    func testAPointerTakesThePlaceThatItIsOn() {
        let word = "package/index.js:3,main.swift:3:5:"
        for (part, expected) in [("index", "package/index.js"), ("js:3", "package/index.js"), ("main", "main.swift"), ("5", "main.swift")] {
            let places = FilePlace.written(in: word, at: word.range(of: part)!.lowerBound)
            XCTAssertEqual(places.lazy.compactMap { $0.file(in: [self.folder.path]) == nil ? nil : $0.path }.first, expected, part)
        }
        XCTAssertTrue(FilePlace.written(in: word, at: word.index(before: word.endIndex)).allSatisfy { $0.file(in: [folder.path]) == nil })
    }

    func testAPathFromTheHomeFolderStartsThere() {
        // Up from it to the root, and down to the test's folder.
        let up = String(repeating: "../", count: URL(fileURLWithPath: NSHomeDirectory()).pathComponents.count - 1)
        let word = "~/\(up)\(folder.path.dropFirst())/main.swift:3"
        XCTAssertEqual(found(word, in: []), "\(word) main.swift 3")
    }

    func testARelativePathIsLookedForInEachFolderInTurn() {
        let folders = ["package", "other"].map { folder.appendingPathComponent($0) }
        XCTAssertEqual(found("only.js:3", in: folders), "only.js:3 other/only.js 3")
        XCTAssertEqual(found("main.swift:3", in: folders + [folder]), "main.swift:3 main.swift 3")
        XCTAssertNil(found("only.js:3", in: []))
    }

    /// A program can print one word of any length, and the pointer moving over it is not to stop the app.
    func testALongWordIsNotGoneThroughWhole() {
        let places = FilePlace.written(in: String(repeating: "(a:1", count: 100_000), at: nil)
        XCTAssertFalse(places.isEmpty)
        XCTAssertLessThan(places.count, 1_000)
        // Without a place, which would end it. Whole, this takes many seconds.
        let word = String(repeating: ":1", count: 100_000)
        let start = Date()
        XCTAssertEqual(FilePlace.written(in: word, at: word.index(word.startIndex, offsetBy: 10_000)), [])
        // Where a path alone could start and end anywhere, and where nothing ends one.
        for part in ["(a.b,", "."] {
            let word = String(repeating: part, count: 100_000)
            XCTAssertLessThan(FilePlace.written(in: word, at: word.index(word.startIndex, offsetBy: 10_000)).count, 1_000)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}
