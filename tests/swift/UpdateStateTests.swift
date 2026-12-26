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

    func testAVersionInstalledInATerminalHasTheNoticeAlsoAfterLaterAndBeforeTheCheckFindsIt() {
        for known in ["v2.0.0", "v1.9.0", nil] {
            var update = found(known)
            update.hideNotice()
            update.found(installed: "v2.0.0")
            XCTAssertEqual(update.noticed, "v2.0.0", "\(known ?? "none") known")
            XCTAssertTrue(update.needsOnlyRestart)
        }
    }

    func testLaterStaysWhenTheInstalledVersionIsFoundAgain() {
        var update = found("v2.0.0")
        update.found(installed: "v2.0.0")
        update.hideNotice()
        update.found(installed: "v2.0.0")
        update.tag = "v2.0.0"
        XCTAssertNil(update.noticed)
    }

    func testNothingAsksForARestartWithoutAVersionToRestartInto() {
        // Older than the one that is out, by number and not by letter.
        var older = found("v2.10.0")
        older.found(installed: "v2.9.0")
        XCTAssertEqual(older.noticed, "v2.10.0")
        XCTAssertFalse(older.needsOnlyRestart)
        // The version that runs, put back.
        var back = found("v2.0.0")
        back.found(installed: "v2.0.0")
        back.found(installed: nil)
        XCTAssertEqual(back.noticed, "v2.0.0")
        XCTAssertFalse(back.needsOnlyRestart)
        var none = found(nil)
        none.found(installed: nil)
        XCTAssertNil(none.noticed)
    }

    func testLaterDuringAnInstallFromTheMenuStaysOnceItIsInstalled() {
        var update = found("v2.0.0")
        update.installing = true
        update.hideNotice()
        update.found(installed: "v2.0.0")
        update.installing = false
        XCTAssertNil(update.noticed)
        XCTAssertTrue(update.needsOnlyRestart)
    }

    func testTheCheckTurnedOffAndOnAgainTellsOfTheInstalledVersion() {
        var update = found("v2.0.0")
        update.found(installed: "v2.0.0")
        update.forget()
        XCTAssertNil(update.noticed)
        update.found(installed: "v2.0.0")
        XCTAssertEqual(update.noticed, "v2.0.0")
    }

    func testThereIsNoRestartWithoutANewerVersion() {
        XCTAssertFalse(found(nil).needsOnlyRestart)
    }
}
