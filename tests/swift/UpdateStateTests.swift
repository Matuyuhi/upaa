import XCTest
@testable import UpaaKit

/// When the toolbar tells of a newer version, and when the app menu's Update and Restart is on.
final class UpdateStateTests: XCTestCase {
    private func found(_ tag: String?, canInstall: Bool = true) -> UpdateState {
        var update = UpdateState(canInstall: canInstall)
        update.tag = tag
        return update
    }

    func testLaterTakesOnlyTheNoticeAway() {
        var update = found("v2.0.0")
        XCTAssertEqual(update.noticed, "v2.0.0")
        update.hideNotice()
        XCTAssertNil(update.noticed)
        XCTAssertEqual(update.installable, "v2.0.0")
    }

    func testAVersionFoundAfterLaterHasANoticeAgain() {
        var update = found("v2.0.0")
        update.hideNotice()
        update.tag = "v3.0.0"
        XCTAssertEqual(update.noticed, "v3.0.0")
        XCTAssertEqual(update.installable, "v3.0.0")
    }

    func testAnInstallAfterLaterHasTheNoticeAgainAlsoOnceItFails() {
        var update = found("v2.0.0")
        update.hideNotice()
        update.installing = true
        XCTAssertEqual(update.noticed, "v2.0.0")
        update.installing = false
        XCTAssertEqual(update.noticed, "v2.0.0")
    }

    func testLaterDuringAnInstallTakesTheNoticeAwayUntilItIsOpenedAgain() {
        for opened in [false, true] {
            var update = found("v2.0.0")
            update.installing = true
            update.hideNotice()
            XCTAssertNil(update.noticed)
            if opened { update.showNotice() }
            // The install fails.
            update.installing = false
            XCTAssertEqual(update.noticed, opened ? "v2.0.0" : nil)
        }
    }

    func testTheCheckTurnedOffForgetsTheVersionUnlessItIsBeingInstalled() {
        for installing in [false, true] {
            var update = found("v2.0.0")
            update.installing = installing
            update.forget()
            XCTAssertEqual(update.noticed, installing ? "v2.0.0" : nil)
        }
    }

    func testThereIsNothingToInstallWithoutANewerVersion() {
        XCTAssertNil(found(nil).noticed)
        XCTAssertNil(found(nil).installable)
    }

    func testACopyThatCannotInstallStillTellsOfTheVersion() {
        let update = found("v2.0.0", canInstall: false)
        XCTAssertEqual(update.noticed, "v2.0.0")
        XCTAssertNil(update.installable)
    }

    func testASecondInstallWaitsForTheFirstToEnd() {
        var update = found("v2.0.0")
        update.installing = true
        XCTAssertNil(update.installable)
        // A failed one can be tried again.
        update.installing = false
        XCTAssertEqual(update.installable, "v2.0.0")
    }

    func testOnlyTheRestartIsLeftOfAnInstalledVersionUntilANewerOne() {
        var update = found("v2.0.0")
        XCTAssertFalse(update.needsOnlyRestart)
        update.installed = "v2.0.0"
        XCTAssertTrue(update.needsOnlyRestart)
        XCTAssertEqual(update.installable, "v2.0.0")
        update.tag = "v3.0.0"
        XCTAssertFalse(update.needsOnlyRestart)
    }

    func testThereIsNoRestartWithoutANewerVersion() {
        XCTAssertFalse(found(nil).needsOnlyRestart)
    }
}
