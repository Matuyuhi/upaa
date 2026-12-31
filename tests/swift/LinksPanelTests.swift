import XCTest
@testable import UpaaKit

/// The Links panel's rows, and the short name that an address has there.
@MainActor
final class LinksPanelTests: XCTestCase {
    func testAnAddressHasAShortNameAndOnGitHubItsRepository() throws {
        for (address, title, place) in [
            ("https://github.com/a/b/pull/42", "PR #42", "a/b"),
            ("https://github.com/a/b/pull/42/files", "PR #42", "a/b"),
            ("https://www.github.com/a/b/issues/12345#comment", "Issue #12345", "a/b"),
            ("https://github.com/a/b/discussions/7", "Discussion #7", "a/b"),
            ("https://github.com/a/b/blob/main/x.swift", "blob/main/x.swift", "a/b"),
            ("https://github.com/a/b/pull/new", "pull/new", "a/b"),
            ("https://github.com/a/b/", "a/b", "a/b"),
            ("https://github.com/", "github.com", nil),
            ("https://www.notion.so/team/Release-plan-0123456789abcdef0123456789abcdef", "Release plan", nil),
            ("https://notion.so/0123456789abcdef0123456789abcdef", "Notion page", nil),
            ("https://site.notion.site/Plan", "Plan", nil),
            // Only Notion's own hosts.
            ("https://notnotion.so/Release-plan", "/Release-plan", nil),
            ("https://example.com/a/b?c=d", "/a/b", nil),
            ("https://example.com", "example.com", nil),
        ] as [(String, String, String?)] {
            let about = LinksPanel.describe(try XCTUnwrap(URL(string: address)))
            XCTAssertEqual(about.title, title, address)
            XCTAssertEqual(about.place, place, address)
        }
    }
    /// Making every row again held the window for a second with a few hundred links (#779).
    func testANewLinkLeavesTheRowsOfTheOthers() throws {
        let panel = LinksPanel(frame: NSRect(x: 0, y: 0, width: 300, height: 300)), config = Config()
        panel.config = { config }
        let old = ["https://a.example/3", "https://a.example/2", "https://b.example/1"].enumerated().map {
            Link(address: $1, seen: Date(timeIntervalSince1970: -Double($0)))
        }
        panel.show(old)
        let titles = ["/3", "/2", "/1"]
        let rows = try titles.map { try panel.label($0) }
        // Its host goes first, with the older one of it.
        panel.show([Link(address: "https://b.example/4", seen: Date(timeIntervalSince1970: 1))] + old)
        for (title, row) in zip(titles, rows) { XCTAssertTrue(try panel.label(title) === row, title) }
        XCTAssertEqual(panel.words.filter { $0.hasPrefix("/") || $0.hasSuffix(".example") },
                       ["b.example", "/4", "/1", "a.example", "/3", "/2"])

        // Another tab's.
        panel.show([old[1]])
        XCTAssertEqual(panel.words.filter { $0.hasPrefix("/") }, ["/2"])
        panel.show([])
        XCTAssertTrue(panel.words.contains("No links yet"), "\(panel.words)")
    }
}
