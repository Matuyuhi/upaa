import AppKit
import XCTest
@testable import UpaaKit

@MainActor
final class NSSplitViewReplacePartTests: XCTestCase {
    /// Splitting one of several panes beside each other the other way puts a new split view in its place (#466).
    func testEveryPartKeepsItsSizeWhereverOneIsReplaced() {
        let size = NSSize(width: 1000, height: 800)
        for vertical in [true, false] {
            for shares in [[1.0, 1], [3, 1], [1, 1, 1], [1, 2, 3], [3, 2, 1], [4, 1, 1, 2]] {
                for index in shares.indices {
                    let split = PaneSplit(vertical: vertical)
                    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
                    window.isReleasedWhenClosed = false
                    window.contentView = split
                    for _ in shares { split.addArrangedSubview(NSView()) }
                    split.setShares(shares)
                    let before = split.arrangedSubviews.map(\.frame)

                    split.replacePart(split.arrangedSubviews[index], with: PaneSplit(vertical: !vertical))
                    split.layoutSubtreeIfNeeded()
                    let after = split.arrangedSubviews.map(\.frame)

                    XCTAssertFalse(before.contains { $0.isEmpty }, "\(shares): \(before)")
                    for (was, now) in zip(before, after) {
                        XCTAssertEqual(now.width, was.width, accuracy: 1, "part \(index) of \(shares), vertical \(vertical)")
                        XCTAssertEqual(now.height, was.height, accuracy: 1, "part \(index) of \(shares), vertical \(vertical)")
                    }
                }
            }
        }
    }
}
