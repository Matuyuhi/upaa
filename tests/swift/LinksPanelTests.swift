import XCTest
@testable import UpaaKit

/// The short name that an address has in the Links panel.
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
}
