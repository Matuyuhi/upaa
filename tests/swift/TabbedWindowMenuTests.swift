import AppKit
import XCTest
@testable import UpaaKit

/// A menu open on a window, when windows close, and what goes on under it.
@MainActor
final class TabbedWindowMenuTests: XCTestCase {
    /// The menu that is open, and what is done meanwhile, one after the other: AppKit returns from the click only once the
    /// menu closed.
    private var menu: NSMenu?
    private var steps: [() -> Void] = []
    /// How long a menu gets to close, in seconds.
    private let limit = 5.0
    /// Closing a window keeps its place, in the defaults of the test runner, not upaa's.
    private let place = "NSWindow Frame \(WindowFrame.name)"
    private var placeBefore: String?

    override func setUp() async throws {
        placeBefore = UserDefaults.standard.string(forKey: place)
        NotificationCenter.default.addObserver(self, selector: #selector(opened), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(closed), name: NSMenu.didEndTrackingNotification, object: nil)
    }

    override func tearDown() async throws {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        NotificationCenter.default.removeObserver(self)
        UserDefaults.standard.set(placeBefore, forKey: place)
    }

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
        let window = try WindowOfNumberedPanes(), other = try WindowOfNumberedPanes()
        let pane = window[1]
        window.window.orderFront(nil)
        window.window.contentView?.layoutSubtreeIfNeeded()

        var stayed = false, outlived = false
        // A menu that closes does so a little later, and one that stays says nothing.
        let settle = 0.5
        steps = [
            { self.goOn(after: settle) },
            { other.tabs.close(other[1]); self.goOn(after: settle) },
            { stayed = self.menu != nil; window.tabs.close(pane); self.goOn(after: self.limit) },
            { outlived = true; self.menu?.cancelTracking() },
        ]
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: pane.convert(NSPoint(x: pane.bounds.midX, y: pane.bounds.midY), to: nil),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        // Taken from the queue, it is the app's current event.
        NSApp.postEvent(click, atStart: true)
        NSApp.sendEvent(try XCTUnwrap(NSApp.nextEvent(matching: .rightMouseDown, until: nil, inMode: .default, dequeue: true)))

        XCTAssertTrue(stayed, "the menu did not open, or closed with another window; steps left: \(steps.count)")
        XCTAssertFalse(outlived, "the menu was still open \(limit) seconds after its window closed")
    }

    /// Its changes are counted in the background first, and then it opened inside a block of the main queue, where the panes
    /// draw and the end of a shell is told: that stood still until the menu closed (#759).
    func testThePanesGoOnUnderTheRepositoryMenuWhichClosesWithItsWindow() throws {
        let folder = try GitFolder()
        defer { try? folder.remove() }
        try folder.repository("repo")
        try folder.repository("repo/inner")
        let window = try WindowOfNumberedPanes()
        let panel = ChangesPanel(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        window.window.contentView?.addSubview(panel)
        window.window.orderFront(nil)
        panel.refresh(directory: folder.path("repo"))
        func button(in view: NSView) -> Clickable? {
            view.toolTip == "Choose Repository" ? view as? Clickable : view.subviews.lazy.compactMap { button(in: $0) }.first
        }
        wait(for: "button of the repository menu") { button(in: panel) != nil }

        var wentOn = false, outlived = false
        steps = [
            {
                DispatchQueue.main.async { wentOn = self.menu != nil; window.tabs.close(window[1]) }
                self.goOn(after: self.limit)
            },
            { outlived = true; self.menu?.cancelTracking() },
        ]
        button(in: panel)?.onClick?()
        wait(for: "repository menu that opened and closed") { self.steps.count < 2 && self.menu == nil }
        XCTAssertTrue(wentOn, "the main queue stood still")
        XCTAssertFalse(outlived, "the menu was still open \(limit) seconds after its window closed")
    }
}
