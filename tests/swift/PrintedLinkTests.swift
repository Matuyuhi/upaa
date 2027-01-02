import XCTest
@testable import UpaaKit

/// Which link Cmd-click takes from a hyperlink's target or a word: a web address, a file, at a line (#682) or not (#811), or a file link.
final class PrintedLinkTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("main.swift").standardizedFileURL }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "text".write(to: file, atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// The link in the text, with the pointer on the part if one is given.
    private func link(_ text: String, on part: String? = nil) -> PrintedLink? {
        let byte = part.map { text.utf8.distance(from: text.startIndex, to: text.range(of: $0)!.lowerBound) }
        return PrintedLink(in: text, at: byte) { [folder.path] }
    }

    func testALineOfAFileThatIsThereIsALink() {
        XCTAssertEqual(link("(main.swift:3:5)"),
                       .place(FilePlace(text: "main.swift:3:5", path: "main.swift", line: 3), file: file))
        XCTAssertNil(link("gone.swift:3"))
        // As a hyperlink's target has a line (#816).
        XCTAssertEqual(link("main.swift#L3-L5"),
                       .place(FilePlace(text: "main.swift#L3-L5", path: "main.swift", line: 3), file: file))
    }

    func testThePathOfAFileThatIsThereIsALinkUnderThePointer() {
        let place = PrintedLink.place(FilePlace(text: "main.swift", path: "main.swift", line: nil), file: file)
        XCTAssertEqual(link("main.swift.", on: "main"), place)
        XCTAssertEqual(link("@main.swift.", on: "main"), place)
        // With its heading, on the name or on the heading (#826).
        let headed = PrintedLink.place(FilePlace(text: "main.swift#install", path: "main.swift", line: nil), file: file)
        for part in ["main", "install"] { XCTAssertEqual(link("main.swift#install.", on: part), headed, part) }
        XCTAssertNil(link("gone.swift", on: "gone"))
        // A hyperlink's target, which is an address.
        XCTAssertNil(link("main.swift"))
        let word = "https://example.com/main.swift](main.swift)"
        XCTAssertEqual(link(word, on: "example"), .address("https://example.com/main.swift"))
        XCTAssertEqual(link(word, on: "main.swift)"), place)
    }

    func testAWebAddressComesBeforeAPlaceInIt() {
        for address in ["https://example.com:8080/main.swift:3", "http://localhost:3000", "https://example.com/(main.swift:3)",
                        "https://example.com/main.swift#L3"] {
            XCTAssertEqual(link(address), .address(address))
        }
    }

    func testOfSeveralLinksInAWordTheOneUnderThePointerIsTaken() {
        let place = PrintedLink.place(FilePlace(text: "main.swift:3", path: "main.swift", line: 3), file: file)
        // As grep -n prints a line that starts with an address.
        let line = "main.swift:3:https://example.com/a,main.swift:3"
        XCTAssertEqual(link(line, on: "main"), place)
        XCTAssertEqual(link(line, on: "example"), .address("https://example.com/a,main.swift:3"))
        let addresses = "日本語[https://example.com/a](https://example.com/b)"
        XCTAssertEqual(link(addresses, on: "/a"), .address("https://example.com/a"))
        XCTAssertEqual(link(addresses, on: "/b"), .address("https://example.com/b"))
        // On neither: an address of the word still opens, but no file.
        XCTAssertEqual(link(addresses, on: "日本語"), .address("https://example.com/a"))
        XCTAssertNil(link("Update(main.swift:3)", on: "Update"))
    }

    func testAFileLinkIsTakenWholeUnlessItHasALine() {
        let address = file.absoluteString
        XCTAssertEqual(link(address), .address(address))
        XCTAssertEqual(link(address + ":3"), .place(FilePlace(text: address + ":3", path: address, line: 3), file: file))
        // Cmd-click says that there is no such file, as for any file link.
        XCTAssertEqual(link("file:///gone.swift:3"), .address("file:///gone.swift:3"))
    }

    func testPathsOnAnotherComputerAreNoLinks() {
        XCTAssertNil(PrintedLink(in: file.path + ":3", at: nil) { nil })
        XCTAssertEqual(PrintedLink(in: "https://example.com", at: nil) { nil }, .address("https://example.com"))
    }
}
