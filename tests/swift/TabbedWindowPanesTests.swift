import XCTest
@testable import UpaaKit

/// Splitting a tab into panes, and going through, sizing and closing them.
@MainActor
final class TabbedWindowPanesTests: XCTestCase {
    /// 1 on the left, and on the right 2 over 3, which has the keyboard.
    private func threePanes() throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes()
        window.tabs.splitRight(nil)
        window.tabs.splitDown(nil)
        window.window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    /// Where a pane is in the window, where up is maxY.
    private func frame(_ pane: TerminalView) -> NSRect { pane.convert(pane.bounds, to: nil) }

    func testASplitPutsANewPaneBesideOrBelowTheOneWithTheKeyboard() throws {
        let window = try threePanes()
        XCTAssertEqual(window.order, "1+2+3*")
        XCTAssertLessThan(frame(window[1]).maxX, frame(window[2]).minX)
        XCTAssertEqual(frame(window[2]).minX, frame(window[3]).minX)
        XCTAssertGreaterThan(frame(window[2]).minY, frame(window[3]).maxY)
        // A pane of a tab that does not show brings its tab to the front.
        window.tabs.newTab(nil)
        XCTAssertEqual(window.order, "1+2+3 4*")
        XCTAssertNotNil(window.tabs.split(window[1], vertical: true))
        XCTAssertEqual(window.order, "1+5*+2+3 4")
    }

    func testThePanesOfATabGoAround() throws {
        let window = try threePanes()
        window.tabs.showNextPane(nil)
        XCTAssertEqual(window.order, "1*+2+3")
        window.tabs.showPreviousPane(nil)
        XCTAssertEqual(window.order, "1+2+3*")
        window.tabs.showPreviousPane(nil)
        XCTAssertEqual(window.order, "1+2*+3")
    }

    func testAnArrowGoesToThePaneOnThatSide() throws {
        let window = try threePanes()
        let moves: [(NSRectEdge, String)] = [
            (.maxY, "1+2*+3"), (.maxY, "1+2*+3"), (.minX, "1*+2+3"), (.minX, "1*+2+3"), (.minY, "1*+2+3"),
            (.maxX, "1+2*+3"), (.minY, "1+2+3*"), (.maxX, "1+2+3*"), (.minX, "1*+2+3"),
        ]
        for (index, (edge, order)) in moves.enumerated() {
            window.tabs.showPane(window.item(edge))
            XCTAssertEqual(window.order, order, "move \(index)")
        }
    }

    func testClosingAPaneGivesItsPlaceToTheOthers() throws {
        let window = try threePanes()
        let right = frame(window[2]).union(frame(window[3]))
        window.tabs.close(window[3])
        XCTAssertEqual(window.order, "1*+2")
        window.window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(frame(window[2]), right)
        // Closing the one without the keyboard leaves it where it is.
        window.tabs.close(window[2])
        XCTAssertEqual(window.order, "1*")
    }

    func testAZoomedPaneFillsTheTabUntilAnotherIsShown() throws {
        let window = try threePanes()
        let before = [1, 2, 3].map { frame(window[$0]) }
        window.tabs.toggleZoom(nil)
        XCTAssertEqual(window.order, "1+2+3*")
        XCTAssertEqual(frame(window[3]), before[0].union(before[1]).union(before[2]))
        XCTAssertTrue(window[1].isHiddenOrHasHiddenAncestor)

        window.tabs.showNextPane(nil)
        window.window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(window.order, "1*+2+3")
        XCTAssertFalse(window[1].isHiddenOrHasHiddenAncestor)
        XCTAssertEqual([1, 2, 3].map { frame(window[$0]) }, before)
    }

    func testAPaneIsNeverSizedToLessThanATenthOfItsSplit() throws {
        let window = try WindowOfNumberedPanes()
        window.tabs.splitRight(nil)
        window.window.contentView?.layoutSubtreeIfNeeded()
        let half = window[1].frame.width
        window.tabs.resizePane(window.item(.minX))
        XCTAssertEqual(window[1].frame.width, half - 10, accuracy: 1)
        window.tabs.resizePane(window.item(.maxX))
        XCTAssertEqual(window[1].frame.width, half, accuracy: 1)
        for _ in 1...100 { window.tabs.resizePane(window.item(.minX)) }
        XCTAssertEqual(window[1].frame.width, (window[1].frame.width + window[2].frame.width) / 10, accuracy: 1)
        window.tabs.equalizePanes(nil)
        XCTAssertEqual(window[1].frame.width, window[2].frame.width, accuracy: 1)
    }
}
