import XCTest
@testable import UpaaKit

final class DockBounceTests: XCTestCase {
    func testTheIconBouncesOnceForBellsAndAgainForEachQuestionUntilUpaaIsSeen() {
        var dock = DockBounce()
        for (call, bounces) in [
            (DockCall.bell, true), (.bell, false), (.question, true), (.question, true), (.bell, false),
        ] {
            XCTAssertEqual(dock.bounces(for: call, active: false), bounces)
        }
        dock.seen()
        XCTAssertTrue(dock.bounces(for: .question, active: false))
        XCTAssertFalse(dock.bounces(for: .bell, active: false), "it has bounced for the question")
    }

    func testTheIconStaysWhileUpaaIsTheActiveApp() {
        var dock = DockBounce()
        XCTAssertFalse(dock.bounces(for: .bell, active: true))
        XCTAssertFalse(dock.bounces(for: .question, active: true))
        XCTAssertTrue(dock.bounces(for: .bell, active: false), "neither counts as a bounce")
    }
}
