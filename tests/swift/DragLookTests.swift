import AppKit
import XCTest
@testable import UpaaKit

/// Only for one look at #717, to be taken out: whether a drag reaches the tab list when its rows change on the way, with the
/// events sent through the window.
@MainActor
final class DragLookTests: XCTestCase {
    func testLook() throws {
        for (name, dotted, between) in [("plain", false, false), ("with a dot", true, false), ("refreshed on the way", false, true)] {
            let window = try WindowOfNumberedPanes()
            _ = try window.tabs.openTab(after: window[1])
            _ = try window.tabs.openTab(after: window[2])
            window.window.orderFront(nil)
            window.window.layoutIfNeeded()
            if dotted { window.tabs.tabs[0].unseen = .output }
            window.tabs.refresh()
            let list = window.list
            func point(_ row: Int) -> NSPoint { let r = list.rect(ofRow: row); return list.convert(NSPoint(x: r.minX + 40, y: r.minY + 14), to: nil) }
            let start = point(0), end = point(2)
            let hit = window.window.contentView?.superview?.hitTest(start)
            print("FACT \(name): order \(window.order), the press is on \(hit.map { String(describing: type(of: $0)) } ?? "nothing")")
            func send(_ type: NSEvent.EventType, _ y: CGFloat) throws {
                window.window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: start.x, y: y), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            try send(.leftMouseDown, start.y)
            print("FACT \(name): after the press \(window.order), the view is in a window: \(hit?.window != nil)")
            for step in 1...10 {
                if between { window.tabs.tabs[0].notice = nil; window.tabs.tabs[0].unseen = step % 2 == 0 ? nil : .output; window.tabs.refresh() }
                try send(.leftMouseDragged, start.y + (end.y - start.y) * CGFloat(step) / 10)
                if step == 5 { print("FACT \(name): dragging \(list.dragging)") }
            }
            try send(.leftMouseUp, end.y)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            print("FACT \(name): at the end \(window.order), dragging \(list.dragging)")
            window.window.orderOut(nil)
        }
    }
}
