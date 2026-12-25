import XCTest
@testable import UpaaKit

/// Which link Cmd-click takes from a hyperlink's target or a word: a web address, a line of a file (#682) or a file link.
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

    private func link(_ text: String) -> PrintedLink? { PrintedLink(in: text) { [folder.path] } }

    func testALineOfAFileThatIsThereIsALink() {
        XCTAssertEqual(link("(main.swift:3:5)"),
                       .place(FilePlace(text: "main.swift:3:5", path: "main.swift", line: 3), file: file))
        XCTAssertNil(link("gone.swift:3"))
        XCTAssertNil(link("main.swift"))
    }

    func testAWebAddressComesBeforeAPlaceInIt() {
        for address in ["https://example.com:8080/main.swift:3", "http://localhost:3000", "https://example.com/(main.swift:3)"] {
            XCTAssertEqual(link(address), .address(address))
        }
    }

    func testAFileLinkIsTakenWholeUnlessItHasALine() {
        let address = file.absoluteString
        XCTAssertEqual(link(address), .address(address))
        XCTAssertEqual(link(address + ":3"), .place(FilePlace(text: address + ":3", path: address, line: 3), file: file))
        // Cmd-click says that there is no such file, as for any file link.
        XCTAssertEqual(link("file:///gone.swift:3"), .address("file:///gone.swift:3"))
    }

    func testPathsOnAnotherComputerAreNoLinks() {
        XCTAssertNil(PrintedLink(in: file.path + ":3") { nil })
        XCTAssertEqual(PrintedLink(in: "https://example.com") { nil }, .address("https://example.com"))
    }
}
