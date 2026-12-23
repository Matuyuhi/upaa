import AppKit
import XCTest
@testable import UpaaKit

/// The name of one tab along the top.
@MainActor
final class TabStripTabTests: XCTestCase {
    private let height: CGFloat = 28
    /// Room for less than one letter of the name.
    private let tight = 2 * TabStripTab.nameInset + 4

    func testANameShowsWholeUnderThePointerOnlyWhileItIsCutShort() throws {
        for title in ["zsh", "Fix the login of the client portal", "ログイン画面の不具合を直す", "✳ Thinking…"] {
            let tab = TabStripTab(id: ObjectIdentifier(self))
            tab.title = title
            for selected in [false, true] {
                tab.isSelected = selected
                for (width, cut) in [(tab.naturalWidth, false), (tight, true)] {
                    tab.setFrameSize(NSSize(width: width, height: height))
                    XCTAssertEqual(try tab.label(title).expandsUnderThePointer, cut, "\(title), selected \(selected), \(width) wide")
                }
            }
        }
    }

    func testVoiceOverReadsTheNameOnce() {
        let tab = TabStripTab(id: ObjectIdentifier(self))
        tab.title = "zsh"
        XCTAssertEqual(tab.accessibilityLabel(), "zsh")
        let inside = NSAccessibility.unignoredChildren(from: tab.subviews).compactMap { $0 as? NSAccessibilityProtocol }
        XCTAssertFalse(inside.contains { $0.accessibilityValue() as? String == "zsh" })
    }
}
