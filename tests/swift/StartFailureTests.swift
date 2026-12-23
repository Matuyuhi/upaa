import CUpaaCore
import XCTest
@testable import UpaaKit

/// Why a pane could not open, in words (#586).
final class StartFailureTests: XCTestCase {
    /// Taken for another, it would have the user quit other apps for nothing, or not at all.
    func testItNamesTheLimitThatWasReached() {
        let own = 12, most = 511
        func reason(_ failure: Int) -> String { StartFailure(UInt8(failure)).reason(own: own, most: most) }
        for number in [own, most] { XCTAssertTrue(reason(UPAA_START_NO_TERMINALS).contains("\(number)")) }
        XCTAssertTrue(reason(UPAA_START_NO_TERMINALS).contains("other apps"))
        XCTAssertTrue(reason(UPAA_START_TOO_MANY_FILES).contains("files"))
        XCTAssertFalse(reason(UPAA_START_TOO_MANY_FILES).contains("other apps"))
        XCTAssertEqual(reason(UPAA_START_OTHER), "Could not start a shell.")
    }

    func testMacOSTellsHowManyTerminalsItAllows() {
        XCTAssertGreaterThan(StartFailure.mostTerminals, 0)
    }
}
