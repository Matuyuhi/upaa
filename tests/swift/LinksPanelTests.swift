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
        list(old, in: panel)
        let titles = ["/3", "/2", "/1"]
        let rows = try titles.map { try panel.label($0) }
        // Its host goes first, with the older one of it.
        list([Link(address: "https://b.example/4", seen: Date(timeIntervalSince1970: 1))] + old, in: panel)
        for (title, row) in zip(titles, rows) { XCTAssertTrue(try panel.label(title) === row, title) }
        XCTAssertEqual(panel.words.filter { $0.hasPrefix("/") || $0.hasSuffix(".example") },
                       ["b.example", "/4", "/1", "a.example", "/3", "/2"])

        // Another tab's.
        list([old[1]], in: panel)
        XCTAssertEqual(panel.words.filter { $0.hasPrefix("/") }, ["/2"])
        list([], in: panel)
        XCTAssertTrue(panel.words.contains("No links yet"), "\(panel.words)")
    }

    /// A row for each of a few hundred links held the window for over a second (#791).
    func testOnlyTheRowsNearTheOnesInSightAreThere() throws {
        let panel = LinksPanel(frame: NSRect(x: 0, y: 0, width: 300, height: 300)), config = Config()
        panel.config = { config }
        let window = NSWindow(contentRect: panel.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = panel
        defer { window.close() }
        list((1...300).map { Link(address: "https://a.example/\($0)", seen: Date(timeIntervalSince1970: -Double($0))) }, in: panel)
        let numbers = { panel.words.compactMap { $0.hasPrefix("/") ? Int($0.dropFirst()) : nil } }
        XCTAssertEqual(numbers().first, 1)
        XCTAssertLessThan(numbers().count, 50)
        let clip = try XCTUnwrap(panel.label("/1").enclosingScrollView?.contentView)
        clip.scroll(to: NSPoint(x: 0, y: try XCTUnwrap(clip.documentView).frame.height - clip.bounds.height))
        panel.layoutSubtreeIfNeeded()
        XCTAssertEqual(numbers().last, 300)
        XCTAssertLessThan(numbers().count, 50)
    }

    func testARowIsAsHighAsItsLines() throws {
        let panel = LinksPanel(frame: NSRect(x: 0, y: 0, width: 300, height: 600)), config = Config()
        panel.config = { config }
        let known = pullRequest("one", 1), unknown = pullRequest("one", 2)
        try answer(known, title: "日本語の題名と 👩‍👩‍👧")
        let links = [unknown, known] + ["https://a.example/plain", "https://site.notion.site/日本語-🎉", "https://xn--r8jz45g.xn--zckzah/"]
            .map { Link(address: $0, seen: Date(timeIntervalSince1970: 0)) }
        list(links, in: panel)
        func check(_ message: String) throws {
            var rows: [Clickable] = [], views: [NSView] = [panel]
            while let view = views.popLast() {
                if let row = view as? Clickable { rows.append(row) } else { views += view.subviews }
            }
            XCTAssertEqual(rows.count, 5, message)
            for row in rows { XCTAssertEqual(row.frame.height, row.fittingSize.height, accuracy: 0.5, "\(message) \(row.words)") }
        }
        try check("listed")
        // The row changes its words where it is.
        try answer(unknown, title: "Second 🎉")
        list(links, in: panel)
        XCTAssertTrue(panel.words.contains("Second 🎉"), "\(panel.words)")
        try check("changed")
    }

    /// Shows the links and lays the panel out, which makes their rows.
    private func list(_ links: [Link], in panel: LinksPanel) {
        panel.show(links)
        panel.layoutSubtreeIfNeeded()
    }

    /// The rows' state does not outlast the test.
    override func tearDown() async throws { PullRequestReads.shared = PullRequestReads() }

    private func pullRequest(_ repository: String, _ number: Int) -> Link {
        Link(address: "https://github.com/a/\(repository)/pull/\(number)", seen: Date(timeIntervalSince1970: Double(number)))
    }

    /// Has GitHub answer that the pull request has the title.
    private func answer(_ link: Link, title: String) throws {
        let answer = #"{"data":{"p0":{"pullRequest":{"title":"\#(title)","state":"MERGED"}}}}"#
        PullRequestReads.shared.take(answer, to: [try XCTUnwrap(PullRequest(link.address))], now: Date())
    }

    func testAPullRequestsRowStaysAndStillFollowsHowItStands() throws {
        let panel = LinksPanel(frame: NSRect(x: 0, y: 0, width: 300, height: 300)), config = Config()
        panel.config = { config }
        let first = pullRequest("one", 1), second = pullRequest("one", 2)
        try answer(first, title: "First")
        list([first], in: panel)
        let row = try panel.label("First")
        list([second, first], in: panel)
        XCTAssertTrue(try panel.label("First") === row)
        XCTAssertTrue(panel.words.contains { $0.hasPrefix("#1") }, "\(panel.words)")

        // It stands otherwise by the time another link comes.
        try answer(first, title: "First again")
        list([second, first, Link(address: "https://a.example/1", seen: Date(timeIntervalSince1970: 0))], in: panel)
        XCTAssertTrue(panel.words.contains("First again"), "\(panel.words)")
        try answer(first, title: "First")

        // One of another repository: each says its own.
        list([pullRequest("two", 3), second, first], in: panel)
        XCTAssertTrue(panel.words.contains { $0.hasPrefix("one#1") }, "\(panel.words)")

        // The list stays, and one of them stands otherwise.
        try answer(second, title: "Second")
        list([pullRequest("two", 3), second, first], in: panel)
        XCTAssertTrue(panel.words.contains("Second") && panel.words.contains("First"), "\(panel.words)")
        list([second], in: panel)
        XCTAssertFalse(panel.words.contains("First"), "\(panel.words)")
        XCTAssertTrue(panel.words.contains { $0.hasPrefix("#2") }, "\(panel.words)")
    }

    func testAChangedConfigMakesTheRowsAgain() throws {
        let panel = LinksPanel(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        var config = Config(text: "")
        panel.config = { config }
        let link = Link(address: "https://a.example/1", seen: Date(timeIntervalSince1970: 1))
        func menu() throws -> [String] {
            let around = sequence(first: try panel.label("/1") as NSView) { $0.superview }
            return try XCTUnwrap(around.compactMap { $0 as? Clickable }.first?.menu).items.map(\.title)
        }
        list([link], in: panel)
        XCTAssertEqual(try menu(), ["Open Link", "Copy Link"])
        config = Config(text: "link-trusted-domain = a.example")
        list([link], in: panel)
        XCTAssertEqual(try menu(), ["Open Link", "Copy Link", "Stop Trusting This Domain"])
    }
}
