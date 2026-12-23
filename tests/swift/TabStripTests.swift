import XCTest
@testable import UpaaKit

/// The tabs along the top: what VoiceOver reads for each, and their width as they come into the toolbar.
@MainActor
final class TabStripTests: XCTestCase {
    private let ids = [NSObject(), NSObject()]

    private func labels(of strip: TabStrip, dots: [String?], opening: [Bool]) -> [String?] {
        strip.show(ids.indices.map {
            (id: ObjectIdentifier(ids[$0]), title: "tab\($0)", dot: dots[$0], waiting: false, bell: false,
             colors: TabColors(), progress: nil, opening: opening[$0])
        }, selected: 0)
        return (strip.accessibilityChildren() ?? []).map { ($0 as? NSView)?.accessibilityLabel() }
    }

    func testATabThatWaitsToOpenIsToldFromTheOthersUntilItOpens() {
        let strip = TabStrip()
        XCTAssertEqual(labels(of: strip, dots: [nil, nil], opening: [false, true]), ["tab0", "tab1, Opens soon"])
        XCTAssertEqual(labels(of: strip, dots: [nil, nil], opening: [false, false]), ["tab0", "tab1"])
    }

    func testTheDotIsReadBeforeThatTheTabOpensSoon() {
        XCTAssertEqual(labels(of: TabStrip(), dots: ["New output", "New output"], opening: [false, true]),
                       ["tab0, New output", "tab1, New output, Opens soon"])
    }

    /// The toolbar measures them as they start to widen from nothing (#516).
    func testTheTabsHaveAWidthAsTheyComeIntoAWindow() {
        let strip = TabStrip()
        strip.room = 400
        _ = labels(of: strip, dots: [nil, nil], opening: [false, false])
        let whole = strip.intrinsicContentSize.width
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView?.addSubview(strip)
        XCTAssertGreaterThan(strip.intrinsicContentSize.width, 0)
        XCTAssertLessThan(strip.intrinsicContentSize.width, whole)
    }
}
