import AppKit
import XCTest
@testable import UpaaKit

/// What the update notice says at each step of an update, also while it stays open (#593).
@MainActor
final class UpdateNoticeTests: XCTestCase {
    private func found(canInstall: Bool = true) -> UpdateState {
        var update = UpdateState(canInstall: canInstall)
        update.tag = "v2.0.0"
        return update
    }

    /// The notice's title, and its buttons but for Later, each with whether it is on.
    private func said(by notice: UpdateNotice) -> [String] {
        let views = (notice.view as? NSStackView)?.arrangedSubviews ?? []
        let title = views.lazy.compactMap { $0 as? NSTextField }.first?.stringValue
        let buttons = views.compactMap { $0 as? NSButton }.filter { $0.title != "Later" }
        return [title ?? "no title"] + buttons.map { $0.title + ($0.isEnabled ? "" : " (off)") }
    }

    func testAnOpenNoticeFollowsTheUpdateToTheRestart() {
        var update = found()
        let notice = UpdateNotice(update)
        XCTAssertEqual(said(by: notice), ["v2.0.0 is available", "Update and Restart"])
        update.installing = true
        notice.update = update
        XCTAssertEqual(said(by: notice), ["v2.0.0 is available", "Updating… (off)"])
        // Installed, and the quit was kept back.
        update.installed = "v2.0.0"
        update.installing = false
        notice.update = update
        XCTAssertEqual(said(by: notice), ["Restart to use 2.0.0", "Restart"])
    }

    func testACopyThatCannotInstallHasNoButtonForIt() {
        XCTAssertEqual(said(by: UpdateNotice(found(canInstall: false))), ["v2.0.0 is available"])
    }
}
