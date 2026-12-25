import XCTest
@testable import UpaaKit

/// The paths with a line that programs print, and the files they are for (#682).
final class FilePlaceTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa places \(UUID().uuidString)")
        for name in ["main.swift", "Makefile", "app/[id]/page.tsx", "app/(auth)/page.tsx", "日本語.md", "package/index.js", "other/only.js"] {
            let file = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "text".write(to: file, atomically: true, encoding: .utf8)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// The first place in the word with a file, as the part of the word it takes, the file from the folder, and the line.
    private func found(_ word: String, in folders: [URL]? = nil) -> String? {
        let folders = (folders ?? [folder]).map(\.path)
        let root = folder.standardizedFileURL.path + "/"
        return FilePlace.written(in: word, at: nil).lazy.compactMap { place in
            place.file(in: folders).map { "\(place.text) \($0.path.replacingOccurrences(of: root, with: "")) \(place.line)" }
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
        ]
        for word in words { XCTAssertNil(found(word), word) }
    }

    func testAPointerTakesThePlaceThatItIsOn() {
        let word = "package/index.js:3,main.swift:3:5:"
        for (part, expected) in [("index", "package/index.js"), ("js:3", "package/index.js"), ("main", "main.swift"), ("5", "main.swift")] {
            let places = FilePlace.written(in: word, at: word.range(of: part)!.lowerBound)
            XCTAssertEqual(places.lazy.compactMap { $0.file(in: [self.folder.path]) == nil ? nil : $0.path }.first, expected, part)
        }
        XCTAssertEqual(FilePlace.written(in: word, at: word.index(before: word.endIndex)), [])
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
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}
