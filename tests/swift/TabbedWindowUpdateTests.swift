import AppKit
import XCTest
@testable import UpaaKit

/// What a window's footer says of an update that is being installed (#550).
@MainActor
final class TabbedWindowUpdateTests: XCTestCase {
    /// The footer's button while it shows.
    private func updating(in window: WindowOfNumberedPanes) -> NSButton? {
        func find(in view: NSView) -> NSButton? {
            if view.isHidden { return nil }
            if let button = view as? NSButton, button.title == "Updating…" { return button }
            for child in view.subviews { if let button = find(in: child) { return button } }
            return nil
        }
        return window.window.contentViewController.flatMap { find(in: $0.view) }
    }

    private func installing() -> UpdateState {
        var update = UpdateState(canInstall: true)
        update.tag = "v2.0.0"
        update.installing = true
        return update
    }

    func testTheFooterSaysItUntilTheUpdateIsInstalledOrFails() throws {
        let window = try WindowOfNumberedPanes()
        XCTAssertNil(updating(in: window))
        window.tabs.update = installing()
        XCTAssertNotNil(updating(in: window))
        window.tabs.update.hideNotice()
        XCTAssertNotNil(updating(in: window), "after Later")
        window.tabs.update.installing = false
        XCTAssertNil(updating(in: window), "failed")

        window.tabs.update = installing()
        XCTAssertNotNil(updating(in: window))
        window.tabs.update = UpdateState(canInstall: true)
        XCTAssertNil(updating(in: window), "installed")
    }

    func testItShowsWholeBesideAProblemTooLongForTheFooter() throws {
        let window = try WindowOfNumberedPanes()
        window.tabs.problems = [String(repeating: "a problem in the config ", count: 20)]
        window.tabs.update = installing()
        window.window.contentViewController?.view.layoutSubtreeIfNeeded()
        let button = try XCTUnwrap(updating(in: window))
        XCTAssertGreaterThanOrEqual(button.frame.width.rounded(.up), button.intrinsicContentSize.width.rounded(.down))
    }
}
