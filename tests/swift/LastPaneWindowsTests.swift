import XCTest
@testable import UpaaKit

/// Which window each tab from last time opens in (#436).
final class LastPaneWindowsTests: XCTestCase {
    /// A shell in the folder, which names its tab too.
    private func shell(_ folder: String, window: Int) -> LastPane {
        LastPane(session: nil, cwd: folder, colors: TabColors(), window: window, tab: folder, index: 0, places: [])
    }

    private func folders(_ panes: [LastPane]) -> [[String]] {
        LastPane.byWindow(LastPane.byTab(panes)).map { $0.map { $0[0].cwd } }
    }

    func testTheTabsOfAWindowStayTogetherInTheirOrder() {
        XCTAssertEqual(folders([shell("/a", window: 2), shell("/b", window: 0), shell("/c", window: 2), shell("/d", window: 1)]),
                       [["/a", "/c"], ["/b"], ["/d"]])
    }

    func testTabsKeptBeforeTheirWindowsWereOpenInOneWindow() {
        let old = [["cwd": "/a", "tab": "a"], ["cwd": "/b", "tab": "b"], ["session": "c", "cwd": "/c"]]
        XCTAssertEqual(folders(old.compactMap(LastPane.init(entries:))), [["/a", "/b", "/c"]])
    }

    /// The first window's record reads as it did before the windows were kept, so an older upaa and a user of one window
    /// see no difference.
    func testTheFirstWindowIsNotWritten() {
        XCTAssertEqual(shell("/a", window: 0).entries, ["cwd": "/a", "tab": "/a"])
        XCTAssertEqual(shell("/a", window: 1).entries, ["cwd": "/a", "tab": "/a", "window": "1"])
    }

    /// A user of one window who does not open the tabs again gets those of both times in one window later.
    func testTabsNotOpenedAgainJoinThoseOfTheWindowOpenSince() {
        let session = LastPane(session: "s", cwd: "/old", colors: TabColors(), window: 0, tab: "s", index: 0, places: [])
        XCTAssertEqual(folders(LastPane.kept(open: [shell("/new", window: 0)], offered: [[session]], limit: 1)), [["/new", "/old"]])
    }

    func testEachWindowsTabsOpenInTheirOwnWindow() {
        let cases: [(last: [Int], empty: [Int], key: Int, open: [Int?], when: String)] = [
            ([0], [0], 0, [0], "one window, as launched"),
            ([0, 1, 2], [0], 0, [0, nil, nil], "several, and the one window of a launch"),
            ([1, 0], [0], 0, [nil, 0], "the launch's window is the second one's in the record"),
            ([0, 1], [0, 1], 1, [0, 1], "the system brought both back"),
            ([1], [0, 1], 0, [1], "it brought back an empty one too, which has the keyboard"),
            ([1], [0], 0, [0], "only the second one had tabs"),
            ([0], [], 0, [0], "something was done in the window since"),
            ([0, 1], [], 1, [1, nil], "and in another one"),
            ([0, 1], [1], 1, [nil, 1], "and not in the key one, which is one of theirs"),
            ([-1, 7], [0], 0, [0, nil], "numbers no window has"),
        ]
        for (last, empty, key, open, when) in cases {
            XCTAssertEqual(LastPane.windows(for: last, empty: empty, key: key), open, when)
        }
    }

    /// Only a window that nothing was done in, and that opens beside another (#511).
    func testAWindowGoesWhereTheTabsWereOnlyWithSeveral() {
        let was = NSRect(x: 100, y: 50, width: 900, height: 600)
        let cases: [(frame: NSRect?, windows: Int, inUse: Bool, goes: NSRect?, when: String)] = [
            (was, 2, false, was, "an empty window, or a new one"),
            (was, 1, false, nil, "the only one, which the launch put where the last one was"),
            (was, 2, true, nil, "one in use"),
            (nil, 2, false, nil, "it was in full screen, or an older upaa kept it"),
        ]
        for (frame, windows, inUse, goes, when) in cases {
            var first = shell("/a", window: 1)
            first.frame = frame
            XCTAssertEqual(LastPane.frame(for: [[first], [shell("/b", window: 1)]], of: windows, inUse: inUse), goes, when)
        }
    }
}
