import AppKit
import XCTest
@testable import UpaaKit

/// Folding panes into the footer and opening them again (#815).
@MainActor
final class TabbedWindowFoldTests: XCTestCase {
    /// 1 on the left, wider than the right, where 2 is over 3, which has the keyboard.
    private func threePanes(script: String = "printf ready; read _") throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(script: script)
        window.tabs.splitRight(nil)
        window.tabs.splitDown(nil)
        settle(window, 3)
        for _ in 1...5 { window.tabs.resizePane(window.item(.maxX)) }
        settle(window, 3)
        return window
    }

    /// Lays the window out, and gives its panes their grids, which they take a little later by themselves.
    private func settle(_ window: WindowOfNumberedPanes, _ panes: Int) {
        window.window.contentView?.layoutSubtreeIfNeeded()
        for number in 1...panes where window[number].window != nil { window[number].fitGrid() }
    }

    private func frame(_ pane: TerminalView) -> NSRect { pane.convert(pane.bounds, to: nil) }
    private func grid(_ pane: TerminalView) -> String { "\(pane.gridSize.cols)x\(pane.gridSize.rows)" }

    private func check(_ window: WindowOfNumberedPanes, _ number: Int, isAt place: NSRect, line: UInt = #line) {
        let now = frame(window[number])
        for (now, place) in [(now.minX, place.minX), (now.minY, place.minY), (now.width, place.width), (now.height, place.height)] {
            XCTAssertEqual(now, place, accuracy: 1, "pane \(number)", line: line)
        }
    }

    func testAFoldedPaneGoesOnAtItsSizeAndComesBackWhereItWas() throws {
        let window = try threePanes()
        let before = [1, 2, 3].map { frame(window[$0]) }, size = grid(window[3]), other = grid(window[2])
        XCTAssertTrue(window.tabs.fold([window[3]]))
        XCTAssertEqual(window.order, "1*+2+3")
        XCTAssertNil(window[3].window)
        settle(window, 3)
        check(window, 1, isAt: before[0])
        check(window, 2, isAt: before[1].union(before[2]))
        XCTAssertNotEqual(grid(window[2]), other)
        XCTAssertEqual(grid(window[3]), size)
        window.tabs.unfold(window[3])
        XCTAssertEqual(window.order, "1*+2+3", "the keyboard moved")
        settle(window, 3)
        for number in 1...3 { check(window, number, isAt: before[number - 1]) }
        XCTAssertEqual(grid(window[3]), size)
    }

    func testAPaneOpensWithItsShareOfAWindowThatHasChangedItsSize() throws {
        let window = try threePanes()
        let share = window[3].frame.height / window[2].frame.height, wide = window[1].frame.width / window[3].frame.width
        let size = grid(window[3])
        window.tabs.fold([window[3]])
        window.window.setContentSize(NSSize(width: 1500, height: 900))
        settle(window, 3)
        XCTAssertEqual(grid(window[3]), size, "it was told of a size that it does not show at")
        window.tabs.unfold(window[3])
        settle(window, 3)
        XCTAssertEqual(window[3].frame.height / window[2].frame.height, share, accuracy: 0.02)
        XCTAssertEqual(window[1].frame.width / window[3].frame.width, wide, accuracy: 0.02)
        XCTAssertGreaterThan(window[3].gridSize.cols, 0)
        XCTAssertNotEqual(grid(window[3]), size)
    }

    func testAllPanesOfASplitCanBeFoldedButNotTheLastOpenOne() throws {
        let window = try threePanes()
        let before = [1, 2, 3].map { frame(window[$0]) }
        XCTAssertFalse(window.tabs.fold([window[1], window[2], window[3]]))
        XCTAssertTrue(window.tabs.fold([window[2], window[3]]))
        XCTAssertFalse(window.tabs.fold([window[1]]))
        settle(window, 3)
        check(window, 1, isAt: before[0].union(before[1]).union(before[2]))
        window.tabs.unfold(window[2])
        settle(window, 3)
        check(window, 1, isAt: before[0])
        check(window, 2, isAt: before[1].union(before[2]))
        window.tabs.unfold(window[3])
        settle(window, 3)
        for number in 1...3 { check(window, number, isAt: before[number - 1]) }
    }

    func testTheKeyFoldsThePaneWithTheKeyboardAndOpensTheLastOneFolded() throws {
        let window = try threePanes()
        window.tabs.foldPane(nil)
        window.tabs.foldPane(nil)
        XCTAssertEqual(window.order, "1+2*+3")
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[3], window[1]])
        window.tabs.toggleFold(nil)
        XCTAssertEqual(window.order, "1*+2+3")
        window.tabs.toggleFold(nil)
        XCTAssertEqual(window.order, "1+2+3*")
        window.tabs.toggleFold(nil)
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[3]])
    }

    func testGoingToAFoldedPaneOpensIt() throws {
        for go in [{ $0.tabs.showPreviousPane(nil) }, { $0.tabs.showPane($0.item(.maxX)) }, { $0.tabs.focus($0[2]) }]
            as [(WindowOfNumberedPanes) -> Void] {
            let window = try WindowOfNumberedPanes()
            window.tabs.splitRight(nil)
            settle(window, 2)
            window.tabs.fold([window[2]])
            XCTAssertEqual(window.order, "1*+2")
            go(window)
            XCTAssertEqual(window.order, "1+2*")
            XCTAssertEqual(window.tabs.tabs[0].folded, [])
        }
    }

    func testClosingTheLastOpenPaneOpensAFoldedOne() throws {
        let window = try threePanes()
        let right = frame(window[2]).union(frame(window[3]))
        window.tabs.fold([window[2]])
        // The split of 2 and 3 goes, and 2 has its place once it opens.
        window.tabs.close(window[3])
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[2]])
        window.tabs.unfold(window[2])
        settle(window, 2)
        check(window, 2, isAt: right)
        window.tabs.fold([window[2]])
        window.tabs.close(window[1])
        XCTAssertEqual(window.order, "2*")
        XCTAssertEqual(window.tabs.tabs[0].folded, [])
        XCTAssertNotNil(window[2].window)
    }

    func testClosingAFoldedPaneLeavesTheOthersAsTheyAre() throws {
        let window = try threePanes()
        window.tabs.fold([window[2]])
        settle(window, 3)
        let before = [1, 3].map { frame(window[$0]) }
        window.tabs.close(window[2])
        XCTAssertEqual(window.order, "1+3*")
        settle(window, 3)
        check(window, 1, isAt: before[0])
        check(window, 3, isAt: before[1])
    }

    func testAZoomedPaneStaysSoAsAnotherFoldsUnlessItIsTheOnlyOne() throws {
        let window = try threePanes()
        window.tabs.toggleZoom(nil)
        window.tabs.fold([window[1]])
        XCTAssertNotNil(window.tabs.tabs[0].zoom)
        window.tabs.fold([window[2]])
        XCTAssertNil(window.tabs.tabs[0].zoom)
        XCTAssertEqual(window.order, "1+2+3*")
        window.tabs.toggleZoom(nil)
        XCTAssertNil(window.tabs.tabs[0].zoom, "there is no other to zoom over")
    }

    func testANewFoldedPaneHasItsSizeAndChangesNothingElse() throws {
        // From a tab that does not show too.
        for isShown in [true, false] {
            let window = try WindowOfNumberedPanes()
            settle(window, 1)
            let before = frame(window[1])
            if !isShown { window.tabs.newTab(nil) }
            let number = isShown ? 2 : 3
            let pane = try window.tabs.split(window[1], vertical: true, folded: true)
            XCTAssertTrue(pane === window[number])
            XCTAssertEqual(window.order, isShown ? "1*+2" : "1+3 2*")
            XCTAssertEqual(window.tabs.tabs[0].folded, [pane])
            XCTAssertNil(pane.window)
            let size = grid(pane)
            XCTAssertNotEqual(size, "0x0")
            window.tabs.showTab(window.item(1))
            settle(window, 1)
            check(window, 1, isAt: before)
            window.tabs.unfold(pane)
            settle(window, number)
            XCTAssertEqual(grid(pane), size, "shown: \(isShown)")
            XCTAssertEqual(pane.frame.width, window[1].frame.width, accuracy: 1)
        }
    }

    /// Not even for a moment, which would end what an input method is composing in it.
    func testThePaneWithTheKeyboardKeepsItAsAFoldedOneOpensBesideIt() throws {
        let window = try WindowOfNumberedPanes()
        var times = 0
        let follow = window[1].onFocus
        window[1].onFocus = {
            follow?()
            times += 1
        }
        _ = try window.tabs.split(window[1], vertical: true, folded: true)
        _ = try window.tabs.split(window[1], vertical: false, folded: true)
        XCTAssertEqual(window.order, "1*+3+2")
        XCTAssertEqual(times, 0, "it got the keyboard back")
    }

    /// It could not be answered, and the ssh gives up after a while (#540).
    func testAQuestionOfSshsOpensItsPane() throws {
        let window = try WindowOfNumberedPanes(config: "")
        window.tabs.splitRight(nil)
        window.tabs.fold([window[2]])
        let asker = SSHAsker(pid: 1, shell: window[2].session.pid, words: "ssh", command: "ssh a@b")
        _ = window[2].questions.ask(SSHQuestion("a@b's password: ", hint: ""), by: asker) { _ in }
        XCTAssertEqual(window.tabs.tabs[0].folded, [])
        XCTAssertEqual(window.order, "1*+2")
        // Folded again unanswered, its chip says so, and not that Claude Code is there.
        window.tabs.fold([window[2]])
        XCTAssertEqual(window.tabs.footer.folded.map(\.state), [.asking(.ssh)])
        XCTAssertNotEqual(window.tabs.footer.folded.first?.name, "Claude Code")
    }

    func testAChipSaysHowACommandEndedThatEndedWhileItWasFolded() throws {
        // Each Return has it go on by one.
        let report = #"printf '\033]7385;%s\007'"#
        let run = report + #" "run=$UPAA_REPORT_KEY;zig build""#, end = report + #" "end=$UPAA_REPORT_KEY;1""#
        let window = try WindowOfNumberedPanes(script: "printf ready; read _; \(run); \(end); printf first; read _; \(run); read _; \(end); read _; \(run); read _")
        window.tabs.splitRight(nil)
        func goOn() { window[2].session.write("\r") }
        func chip() -> FoldedPane? {
            window.tabs.refresh()
            return window.tabs.footer.folded.first
        }
        goOn()
        wait(for: "end of the first command") { window[2].session.lastCommand != nil }
        window.tabs.fold([window[2]])
        XCTAssertEqual(chip()?.state, .failed(code: 1))
        XCTAssertEqual(chip()?.isNews, false, "the user saw it end")
        XCTAssertEqual(chip()?.name, "zig")
        goOn()
        wait(for: "second command") { chip()?.state == .idle }
        goOn()
        wait(for: "its end") { chip()?.isNews == true }
        goOn()
        wait(for: "third command") { chip()?.isNews == false }
    }
}
