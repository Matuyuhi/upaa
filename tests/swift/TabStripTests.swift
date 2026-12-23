import XCTest
@testable import UpaaKit

/// What VoiceOver reads for each tab along the top.
@MainActor
final class TabStripTests: XCTestCase {
    private let ids = [NSObject(), NSObject()]

    private func labels(of strip: TabStrip, dots: [String?], opening: [Bool]) -> [String?] {
        strip.show(ids.indices.map {
            (id: ObjectIdentifier(ids[$0]), title: "tab\($0)", dot: dots[$0], waiting: false, bell: false,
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
}
