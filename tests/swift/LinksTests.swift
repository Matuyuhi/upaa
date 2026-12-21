import XCTest
@testable import UpaaKit

/// Links.find and Links.add pick addresses out of what a pane prints, for the links panel.
final class LinksTests: XCTestCase {
    func testAddressInASentenceLeavesThePunctuation() {
        XCTAssertEqual(Links.find(in: "Opened https://github.com/Matuyuhi/upaa/pull/70 for review."),
                       ["https://github.com/Matuyuhi/upaa/pull/70"])
        XCTAssertEqual(Links.find(in: "See https://example.com/a, https://example.com/b; or https://example.com/c!"),
                       ["https://example.com/a", "https://example.com/b", "https://example.com/c"])
    }

    func testMarkdownLink() {
        XCTAssertEqual(Links.find(in: "It closes [#16](https://github.com/Matuyuhi/upaa/issues/16)."),
                       ["https://github.com/Matuyuhi/upaa/issues/16"])
    }

    func testMarkdownLinkWithTheAddressAsItsText() {
        XCTAssertEqual(Links.find(in: "[https://example.com/a](https://example.com/b)"),
                       ["https://example.com/a", "https://example.com/b"])
    }

    func testBadge() {
        let text = "[![test](https://example.com/badge.svg)](https://example.com/workflow)"
        XCTAssertEqual(Links.find(in: text), ["https://example.com/badge.svg", "https://example.com/workflow"])
    }

    func testBracketsThatAreTheAddressesOwnStay() {
        XCTAssertEqual(Links.find(in: "(see https://en.wikipedia.org/wiki/Swift_(programming_language))"),
                       ["https://en.wikipedia.org/wiki/Swift_(programming_language)"])
        XCTAssertEqual(Links.find(in: "(https://example.com/a)"), ["https://example.com/a"])
    }

    func testEndsAtAQuoteMarkAnAngleBracketOrTextNotASCII() {
        XCTAssertEqual(Links.find(in: #"url="https://example.com/x" <https://example.com/y>"#),
                       ["https://example.com/x", "https://example.com/y"])
        XCTAssertEqual(Links.find(in: "詳細はhttps://example.com/docsを見てください"), ["https://example.com/docs"])
    }

    func testColorsAroundAnAddressAreNotPartOfIt() {
        XCTAssertEqual(Links.find(in: "\u{1b}[34mhttps://example.com/blue\u{1b}[0m done"), ["https://example.com/blue"])
    }

    func testHyperlinkTarget() {
        let text = "\u{1b}]8;;https://github.com/Matuyuhi/upaa/pull/64\u{1b}\\a label\u{1b}]8;;\u{1b}\\\n"
            + "\u{1b}]8;id=1;https://example.com/bel\u{7}other\u{1b}]8;;\u{7}"
        XCTAssertEqual(Links.find(in: text), ["https://github.com/Matuyuhi/upaa/pull/64", "https://example.com/bel"])
    }

    func testAnOSCWithAnAddressInItIsNotText() {
        // A window title is no link the user sees.
        XCTAssertEqual(Links.find(in: "\u{1b}]0;https://example.com/title\u{7}$ "), [])
    }

    func testEachAddressOnce() {
        let text = "https://example.com/a https://example.com/a\n\u{1b}]8;;https://example.com/a\u{7}x\u{1b}]8;;\u{7}"
        XCTAssertEqual(Links.find(in: text), ["https://example.com/a"])
    }

    func testNoHostIsNoAddress() {
        XCTAssertEqual(Links.find(in: "curl https:// and http://."), [])
    }

    func testOnlyWeb() {
        XCTAssertEqual(Links.find(in: "ftp://example.com file:///etc/hosts mailto:a@example.com"), [])
    }

    private let start = Date(timeIntervalSinceReferenceDate: 0)

    func testAddKeepsTheOrderAndEachOnce() {
        var links: [Link] = []
        Links.add(["https://example.com/a", "https://example.com/b"], to: &links, now: start)
        Links.add(["https://example.com/b", "https://example.com/c"], to: &links, now: start + 5)
        XCTAssertEqual(links.map(\.address), ["https://example.com/a", "https://example.com/b", "https://example.com/c"])
        XCTAssertEqual(links[1].seen, start, "an address keeps when it was first seen")
    }

    func testAddReplacesAnAddressCutWhileItWasPrinted() {
        var links: [Link] = []
        Links.add(["https://example.com/a", "https://example.com/rep"], to: &links, now: start)
        Links.add(["https://example.com/repository"], to: &links, now: start + 1)
        XCTAssertEqual(links.map(\.address), ["https://example.com/a", "https://example.com/repository"])
    }

    func testAddKeepsAShorterAddressSeenLongAgo() {
        var links: [Link] = []
        Links.add(["https://example.com/rep"], to: &links, now: start)
        Links.add(["https://example.com/repository"], to: &links, now: start + 60)
        XCTAssertEqual(links.map(\.address), ["https://example.com/rep", "https://example.com/repository"])
    }

    func testAddKeepsAShorterAddressPrintedWholeToo() {
        var links: [Link] = []
        Links.add(["https://example.com/rep"], to: &links, now: start)
        Links.add(["https://example.com/rep", "https://example.com/repository"], to: &links, now: start + 1)
        XCTAssertEqual(links.map(\.address), ["https://example.com/rep", "https://example.com/repository"])
    }
}
