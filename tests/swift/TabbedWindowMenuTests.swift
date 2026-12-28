import AppKit
import XCTest
@testable import UpaaKit

/// The menu open on a window, when windows close.
@MainActor
final class TabbedWindowMenuTests: XCTestCase {
    /// The menu that is open, and what is done meanwhile, one after the other: AppKit returns from the click only once the
    /// menu closed.
    private var menu: NSMenu?
    private var steps: [() -> Void] = []

    @objc private func opened(_ notification: Notification) {
        menu = notification.object as? NSMenu
        next()
    }

    @objc private func closed(_ notification: Notification) { menu = nil }

    @objc private func next() { if !steps.isEmpty { steps.removeFirst()() } }

    private func goOn(after seconds: TimeInterval) {
        perform(#selector(next), with: nil, afterDelay: seconds, inModes: [.common])
    }

    /// It was no longer drawn, but still took the keys, and brought the closed window back (#757).
    func testAnOpenMenuClosesWithItsWindowAndNotWithAnother() throws {
        // Closing a window keeps its place, in the defaults of the test runner, not upaa's.
        let place = "NSWindow Frame \(WindowFrame.name)", before = UserDefaults.standard.string(forKey: place)
        defer { UserDefaults.standard.set(before, forKey: place) }
        let window = try WindowOfNumberedPanes(), other = try WindowOfNumberedPanes()
        let pane = window[1]
        window.window.orderFront(nil)
        window.window.contentView?.layoutSubtreeIfNeeded()
        NotificationCenter.default.addObserver(self, selector: #selector(opened), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSMenu.didEndTrackingNotification, object: nil)
        defer { NotificationCenter.default.removeObserver(self) }

        var stayed = false, outlived = false
        // A menu that closes does so a little later, and one that stays says nothing.
        let settle = 0.5, limit = 5.0
        steps = [
            { self.goOn(after: settle) },
            { other.tabs.close(other[1]); self.goOn(after: settle) },
            { stayed = self.menu != nil; window.tabs.close(pane); self.goOn(after: limit) },
            { outlived = true; self.menu?.cancelTracking() },
        ]
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: pane.convert(NSPoint(x: pane.bounds.midX, y: pane.bounds.midY), to: nil),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        // Taken from the queue, it is the app's current event.
        NSApp.postEvent(click, atStart: true)
        NSApp.sendEvent(try XCTUnwrap(NSApp.nextEvent(matching: .rightMouseDown, until: nil, inMode: .default, dequeue: true)))
        NSObject.cancelPreviousPerformRequests(withTarget: self)

        XCTAssertTrue(stayed, "the menu did not open, or closed with another window; steps left: \(steps.count)")
        XCTAssertFalse(outlived, "the menu was still open \(limit) seconds after its window closed")
    }
}
