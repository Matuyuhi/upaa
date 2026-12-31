import AppKit
import XCTest
@testable import UpaaKit

/// Thousands of views in rows, of which only those near what the scroll view shows are there (#779).
@MainActor
final class FlowViewTests: XCTestCase {
    private let count = 3000
    private let size = NSSize(width: 60, height: 20)
    private var window: NSWindow!
    private var scroll: NSScrollView!
    private var flow: FlowView!
    private var rows: NSStackView!
    private var isVoiceOverOn = false

    override func setUp() async throws {
        flow = FlowView(sizes: Array(repeating: size, count: count),
                        isVoiceOverOn: { [unowned self] in self.isVoiceOverOn },
                        make: { NSTextField(labelWithString: "\($0)") })
        rows = NSStackView()
        scroll = Chrome.scroller(rows)
        rows.edgeInsets = NSEdgeInsets()
        rows.addFullWidth(flow)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: .borderless,
                          backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        window.layoutIfNeeded()
    }

    override func tearDown() async throws { window.close() }

    /// The numbers of the views that are there.
    private var there: Set<Int> { Set(flow.words.compactMap(Int.init)) }

    /// The numbers of the views the scroll view shows any of.
    private var inSight: Set<Int> {
        let sight = flow.convert(scroll.contentView.bounds, from: scroll.contentView)
        return Set(flow.subviews.filter { $0.frame.intersects(sight) }
            .compactMap { ($0 as? NSTextField).flatMap { Int($0.stringValue) } })
    }

    func testOnlyTheViewsNearTheOnesInSightAreThere() throws {
        // Four to a row: 4 * 60 and the space between them.
        XCTAssertTrue(inSight.isSuperset(of: 0..<32), "\(inSight.sorted())")
        XCTAssertLessThan(there.count, 200)

        let clip = scroll.contentView
        let end = NSPoint(x: 0, y: flow.frame.height - clip.bounds.height)
        clip.scroll(to: end)
        window.layoutIfNeeded()
        XCTAssertTrue(inSight.isSuperset(of: (count - 32)..<count), "\(inSight.sorted())")
        XCTAssertFalse(there.contains(0))
        XCTAssertLessThan(there.count, 200)

        clip.scroll(to: .zero)
        window.layoutIfNeeded()
        XCTAssertTrue(inSight.isSuperset(of: 0..<32), "\(inSight.sorted())")
    }

    func testItFollowsRowsThatComeAndGoOverIt() {
        func row() -> NSView {
            let view = NSView()
            view.heightAnchor.constraint(equalToConstant: 5000).isActive = true
            return view
        }
        let over = row()
        rows.addFullWidth(over, at: 0)
        window.layoutIfNeeded()
        XCTAssertEqual(there, [])
        over.removeFromSuperview()
        window.layoutIfNeeded()
        XCTAssertTrue(inSight.isSuperset(of: 0..<32), "\(inSight.sorted())")

        // The rows are as high as before when the one over it goes under it.
        rows.addFullWidth(over, at: 0)
        window.layoutIfNeeded()
        over.removeFromSuperview()
        rows.addFullWidth(row())
        window.layoutIfNeeded()
        XCTAssertTrue(inSight.isSuperset(of: 0..<32), "\(inSight.sorted())")
    }

    func testVoiceOverHasAllOfThemOnceItIsTurnedOn() {
        // As macOS tells that it was turned on.
        isVoiceOverOn = true
        NSWorkspace.shared.willChangeValue(for: \.isVoiceOverEnabled)
        NSWorkspace.shared.didChangeValue(for: \.isVoiceOverEnabled)
        wait(for: "all of the views") {
            window.layoutIfNeeded()
            return there.count == count
        }
    }

    func testItWrapsAgainAtAnotherWidth() throws {
        let height = flow.frame.height
        window.setContentSize(NSSize(width: 150, height: 200))
        window.layoutIfNeeded()
        // Two to a row in place of four.
        XCTAssertEqual(flow.frame.height, 2 * height, accuracy: size.height)
        let first = flow.subviews.filter { $0.frame.minY == 0 }
        XCTAssertEqual(first.count, 2)
        window.setContentSize(NSSize(width: 300, height: 400))
        window.layoutIfNeeded()
        XCTAssertEqual(flow.frame.height, height, accuracy: 1)
        XCTAssertTrue(inSight.isSuperset(of: 0..<64), "\(inSight.sorted())")
    }
}
