import XCTest
@testable import UpaaKit

/// The tabs along the top: what VoiceOver reads for each, their width as they come into the toolbar, and what the pointer
/// does to them.
@MainActor
final class TabStripTests: XCTestCase {
    private let ids = (0..<4).map { _ in UUID() }

    private func labels(of strip: TabStrip, dots: [String?], opening: [Bool]) -> [String?] {
        strip.show(dots.indices.map {
            (id: ids[$0], title: "tab\($0)", dot: dots[$0], waiting: false, bell: false,
             colors: TabColors(), progress: nil, opening: opening[$0], project: nil)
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

    // MARK: The pointer

    private let width: CGFloat = 800

    private func makeStrip() -> TabStrip {
        let strip = TabStrip()
        strip.room = width
        strip.frame.size = NSSize(width: width, height: 28)
        show([0, 1, 2, 3], in: strip)
        return strip
    }

    /// Shows the tabs by their numbers, of which 0 and 1 are in one project, and 2 and 3 in another.
    private func show(_ order: [Int], in strip: TabStrip) {
        strip.show(order.map {
            (id: ids[$0], title: "tab\($0)", dot: nil, waiting: false, bell: false, colors: TabColors(), progress: nil,
             opening: false, project: Project(path: $0 < 2 ? "/a/.git" : "/b/.git"))
        }, selected: 0)
        // At once: without a window, the tabs do not get where they slide to.
        strip.layout()
    }

    private func event(_ type: NSEvent.EventType, at x: CGFloat) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 14), modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Where the middle of the tab at the place is.
    private func middle(of place: Int, in strip: TabStrip) throws -> CGFloat {
        try XCTUnwrap(strip.accessibilityChildren()?[place] as? NSView).frame.midX
    }

    func testATabIsDraggedAmongThoseOfItsProject() throws {
        for (tab, end, by) in [(0, width, 1), (1, 0, -1), (1, width, nil), (2, 0, nil), (3, 0, -1)] as [(Int, CGFloat, Int?)] {
            let strip = makeStrip()
            var moved: Int?
            strip.onMove = { id, by in moved = id == self.ids[tab] ? by : nil }
            strip.mouseDown(with: try event(.leftMouseDown, at: try middle(of: tab, in: strip)))
            strip.mouseDragged(with: try event(.leftMouseDragged, at: end))
            strip.mouseUp(with: try event(.leftMouseUp, at: end))
            XCTAssertEqual(moved, by, "\(tab) to \(end)")
        }
    }

    func testAPressIsForTheTabPressedThoughTheTabsChangePlaces() throws {
        let strip = makeStrip()
        var selected: Int?
        strip.onSelect = { selected = $0 }
        let start = try middle(of: 1, in: strip)
        strip.mouseDown(with: try event(.leftMouseDown, at: start))
        show([2, 3, 0, 1], in: strip)
        strip.mouseUp(with: try event(.leftMouseUp, at: start))
        XCTAssertEqual(selected, 3)
    }
}
