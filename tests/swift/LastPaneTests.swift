import AppKit
import XCTest
@testable import UpaaKit

/// The panes kept for the next launch, and the splits their tabs open again with (#383).
@MainActor
final class LastPaneTests: XCTestCase {
    private let size = NSSize(width: 1000, height: 600)

    private func session(_ name: String, window: Int = 0, tab: String? = "t", index: Int = 0,
                         _ places: [PanePlace] = []) -> LastPane {
        LastPane(session: name, cwd: "/tmp/\(name)", colors: TabColors(text: .red), window: window, tab: tab, index: index,
                 places: places)
    }

    /// A shell in the folder, which its tab is named after unless it is beside another pane.
    private func shell(_ folder: String, tab: String? = nil, _ places: [PanePlace] = []) -> LastPane {
        LastPane(session: nil, cwd: folder, colors: TabColors(), window: 0, tab: tab ?? folder, index: 0, places: places)
    }

    private func place(_ vertical: Bool, _ index: Int, _ share: Double) -> PanePlace {
        PanePlace(vertical: vertical, index: index, share: share)
    }

    /// The tree in short: a pane's session, or the parts of a split, "|" between those side by side and "/" between
    /// those one above the other.
    private func shape(_ tree: PaneTree) -> String {
        switch tree {
        case .pane(let pane): return pane.session ?? pane.cwd
        case .split(let vertical, let parts):
            return "(" + parts.map { shape($0.tree) }.joined(separator: vertical ? "|" : "/") + ")"
        }
    }

    /// Lays the tree out as a tab of the size, and gives each pane's view by its session.
    private func layOut(_ tree: PaneTree) throws -> (top: NSView, panes: [String: NSView]) {
        var panes: [String: NSView] = [:]
        let top = try XCTUnwrap(tree.view { pane in
            let view = NSView()
            panes[pane.session ?? pane.cwd] = view
            return view
        })
        top.frame.size = size
        (top as? PaneSplit)?.size()
        return (top, panes)
    }

    // MARK: The record

    func testAnEntryComesBackAsItWasKept() throws {
        var kept = session("a", window: 1, index: 2, [place(true, 1, 0.25), place(false, 0, 0.5)])
        kept.focused = true
        kept.folded = true
        kept.frame = NSRect(x: -1200.5, y: 40, width: 900, height: 600)
        let back = try XCTUnwrap(LastPane(entries: kept.entries))
        XCTAssertEqual(back.session, "a")
        XCTAssertEqual(back.cwd, "/tmp/a")
        XCTAssertEqual(back.colors, TabColors(text: .red))
        XCTAssertEqual(back.window, 1)
        XCTAssertEqual(back.tab, "t")
        XCTAssertEqual(back.index, 2)
        XCTAssertEqual(back.places, kept.places)
        XCTAssertTrue(back.focused)
        XCTAssertTrue(back.folded)
        XCTAssertEqual(back.frame, kept.frame)
        XCTAssertEqual(back.entries, kept.entries)
    }

    /// The tab's name finds its entry in File > Recent Tabs, so a tab with one pane has it too (#422).
    func testATabWithOnePaneIsKeptWithItsName() throws {
        XCTAssertEqual(session("a").entries, ["session": "a", "cwd": "/tmp/a", "text-color": "red", "tab": "t"])
        XCTAssertEqual(try XCTUnwrap(LastPane(entries: shell("/a").entries)).tab, "/a")
    }

    func testEntriesFromBeforeTheSplitsOpenATabEach() throws {
        let old = [["session": "a", "cwd": "/a", "text-color": "red"], ["session": "b", "cwd": "/b"]]
        let tabs = LastPane.byTab(old.compactMap(LastPane.init(entries:)))
        XCTAssertEqual(tabs.map { $0.map(\.session) }, [["a"], ["b"]])
        XCTAssertEqual(tabs[0][0].colors, TabColors(text: .red))
        XCTAssertEqual(tabs.map { shape(PaneTree($0)) }, ["a", "b"])
    }

    func testDamagedEntriesStillOpen() throws {
        XCTAssertNil(LastPane(entries: ["session": "a"]))
        for places in ["", "[", "{}", "[{}]", #"[{"index":0,"share":"wide","vertical":true}]"#,
                       #"[{"index":1e99,"share":1,"vertical":true}]"#] {
            let back = LastPane(entries: ["session": "a", "cwd": "/a", "tab": "t", "places": places])
            XCTAssertEqual(back?.places, [], places)
        }
        for number in ["", "one", "1.5"] {
            let back = LastPane(entries: ["cwd": "/a", "tab": "t", "index": number, "window": number])
            XCTAssertEqual(back?.index, 0, number)
            XCTAssertEqual(back?.window, 0, number)
        }
        for frame in ["", "here", "{{0, 0}, {0, 0}}", "{{0, 0}, {900, -600}}", "{{1e999, 0}, {900, 600}}", "{{0, 0}, {1e9, 600}}"] {
            let back = LastPane(entries: ["cwd": "/a", "tab": "t", "frame": frame])
            XCTAssertNotNil(back, frame)
            XCTAssertNil(back?.frame, frame)
        }
    }

    /// Only its folder and its place: nothing says what ran in it, so nothing can run again.
    func testAShellIsKeptWithoutWhatRanInIt() throws {
        let entries = shell("/a", tab: "t", [place(true, 1, 0.5)]).entries
        XCTAssertEqual(Set(entries.keys), ["cwd", "tab", "places"])
        let back = try XCTUnwrap(LastPane(entries: entries))
        XCTAssertNil(back.session)
        XCTAssertEqual(back.cwd, "/a")
    }

    func testSessionsAreGroupedByTheirTab() {
        let side = [place(true, 0, 0.5)]
        let tabs = LastPane.byTab([session("a", tab: "x", side), session("b", tab: nil), session("c", tab: "y", side),
                                            session("d", tab: "x", side), session("e", tab: nil)])
        XCTAssertEqual(tabs.map { $0.map(\.session) }, [["a", "d"], ["b"], ["c"], ["e"]])
    }

    // MARK: What opens again

    private func names(_ tabs: [[LastPane]]) -> [[String]] { tabs.map { $0.map { $0.session ?? $0.cwd } } }

    func testTabsWithShellsOnlyOpenInTheirPlacesToo() {
        let left = [place(true, 0, 0.5)], right = [place(true, 1, 0.5)]
        let kept = [shell("/first"), session("a", left), shell("/b", tab: "t", right), shell("/x", tab: "x", left),
                    shell("/y", tab: "x", right), shell("/last")]
        XCTAssertEqual(names(LastPane.left(of: kept, running: [])), [["/first"], ["a", "/b"], ["/x", "/y"], ["/last"]])
    }

    func testShellsBesideASessionThatIsBackOrGoneDoNotOpenWithoutIt() {
        let kept = [session("a", [place(true, 0, 0.5)]), shell("/b", tab: "t", [place(true, 1, 0.5)]), shell("/alone")]
        XCTAssertEqual(names(LastPane.left(of: kept, running: ["a"])), [["/alone"]])
        XCTAssertEqual(names(LastPane.left(of: kept, running: [], exists: { $0 != "/tmp/a" })), [["/alone"]])
    }

    func testAShellAloneWhoseFolderIsGoneOpensAtHome() {
        XCTAssertEqual(names(LastPane.left(of: [shell("/gone")], running: [], exists: { $0 != "/gone" })), [[NSHomeDirectory()]])
    }

    /// A file from before every pane was kept opens one pane of the tab, so the button still has those that were beside it (#422).
    func testAPaneOpenedFromRecentTabsIsNotOfferedAndThoseBesideItAre() {
        let id = UUID()
        func pane(_ folder: String, _ index: Int, tab: UUID) -> LastPane {
            LastPane(session: nil, cwd: folder, colors: TabColors(), window: 0, tab: tab.uuidString, index: index, places: [])
        }
        let opened = ClosedTabs.Tab(id: id, title: "", cwd: "/b", closed: Date(), index: 0, claude: nil, colors: nil,
                                    lengths: nil, pane: 1, panes: nil)
        let left = LastPane.offered([pane("/a", 0, tab: id), pane("/b", 1, tab: id), pane("/c", 2, tab: id), pane("/other", 1, tab: UUID())],
                                    without: opened, screens: [[1], [2], [3]])
        XCTAssertEqual(left.map(\.cwd), ["/a", "/c", "/other"])
        XCTAssertEqual(left.map(\.screen), [[1], [3], []])
    }

    func testATabOpenedFromRecentTabsWithAllItsPanesIsNotOffered() {
        let id = UUID()
        func pane(_ folder: String, _ index: Int, tab: UUID) -> LastPane {
            LastPane(session: nil, cwd: folder, colors: TabColors(), window: 0, tab: tab.uuidString, index: index, places: [])
        }
        let panes = [pane("/a", 0, tab: id), pane("/b", 1, tab: id), pane("/c", 2, tab: id)]
        let opened = ClosedTabs.Tab(id: id, title: "", cwd: "/b", closed: Date(), index: 0, claude: nil, colors: nil,
                                    lengths: [1, 1, 1], pane: 1, panes: panes.map(\.entries))
        let left = LastPane.offered(panes + [pane("/other", 1, tab: UUID())], without: opened, screens: [[1], [2], [3]])
        XCTAssertEqual(left.map(\.cwd), ["/other"])
    }

    // MARK: What the next launch offers

    func testEveryPaneOpenIsOffered() {
        let open = (1...30).flatMap { [shell("/\($0)"), session("\($0)", tab: "\($0)")] }
        XCTAssertEqual(LastPane.kept(open: open, offered: [], limit: 2).map(\.entries), open.map(\.entries))
    }

    func testOfTheTabsNotOpenedAgainThoseWithSessionsAreOfferedAfterTheOpenOnes() {
        let offered = [[shell("/old")], [session("a"), shell("/a", tab: "t")], [session("b", tab: "b")], [session("c", tab: "c")]]
        XCTAssertEqual(names([LastPane.kept(open: [shell("/new")], offered: offered, limit: 2)]), [["/new", "a", "/a", "b"]])
    }

    func testWithNothingOpenedSinceAllThatWasOfferedStays() {
        let offered = [[shell("/old")], [session("a")], [session("b", tab: "b")]]
        XCTAssertEqual(names([LastPane.kept(open: [], offered: offered, limit: 1)]), [["/old", "a", "b"]])
    }

    func testAShellWhoseFolderIsGoneOpensInTheFolderOfItsTabsFirstSession() {
        let kept = [shell("/gone", tab: "t", [place(true, 0, 0.2)]), shell("/here", tab: "t", [place(true, 1, 0.2)]),
                    session("a", [place(true, 2, 0.3)]), session("b", [place(true, 3, 0.3)])]
        let tabs = LastPane.left(of: kept, running: [], exists: { $0 != "/gone" })
        XCTAssertEqual(tabs.map { $0.map(\.cwd) }, [["/tmp/a", "/here", "/tmp/a", "/tmp/b"]])
        XCTAssertNil(tabs[0][0].session)
        XCTAssertEqual(tabs[0][0].places, kept[0].places)
    }

    func testTheLimitCountsSessionsNotShells() {
        let side = [place(true, 0, 0.5)]
        let kept = [shell("/1", side), session("a", side), shell("/2", side), session("b", tab: nil), session("c", tab: nil)]
        XCTAssertEqual(LastPane.first(2, of: kept).map { $0.session ?? $0.cwd }, ["/1", "a", "/2", "b"])
        XCTAssertEqual(LastPane.first(1, of: kept).map { $0.session ?? $0.cwd }, ["/1", "a", "/2"])
    }

    // MARK: The splits

    func testPanesThatAreNotOpenedLeaveTheirRoom() {
        let a = session("a", [place(true, 0, 0.5)])
        let b = session("b", [place(true, 2, 0.25), place(false, 0, 0.5)])
        let c = session("c", [place(true, 2, 0.25), place(false, 1, 0.5)])
        XCTAssertEqual(shape(PaneTree([a, b, c])), "(a|(b/c))")
        XCTAssertEqual(shape(PaneTree([b, c])), "(b/c)")
        XCTAssertEqual(shape(PaneTree([a, c])), "(a|c)")
        XCTAssertEqual(shape(PaneTree([c])), "c")
    }

    func testPlacesThatDoNotFitTogetherOpenSideBySide() throws {
        let damaged: [[[PanePlace]]] = [
            [[place(true, 0, 0.5)], [place(false, 1, 0.5)]],
            [[place(true, 0, 0.5)], [place(true, 0, 0.5)]],
            [[place(true, 0, 0.5)], [place(true, 0, 0.5), place(true, 1, 0.5)]],
            [[place(true, 0, -1)], [place(true, 1, 0.5)]],
            [[place(true, 0, 1e300)], [place(true, 1, 0.5)]],
        ]
        for places in damaged {
            let tree = PaneTree([session("a", places[0]), session("b", places[1])])
            XCTAssertEqual(shape(tree), "(a|b)")
            let (_, panes) = try layOut(tree)
            XCTAssertEqual(try XCTUnwrap(panes["a"]).frame.width, size.width / 2, accuracy: 1)
        }
        let none = PaneTree([session("a", [place(true, 0, 0)]), session("b", [place(true, 1, 0)])])
        XCTAssertNoThrow(try layOut(none))
    }

    /// The splits made again have the shape and the sizes that the places were read from.
    func testTheSplitsComeBackAsTheyWere() throws {
        let kept = [
            session("a", [place(true, 0, 0.7)]),
            session("b", [place(true, 1, 0.1), place(false, 0, 0.2)]),
            session("c", [place(true, 1, 0.1), place(false, 1, 0.8), place(true, 0, 0.5)]),
            session("d", [place(true, 1, 0.1), place(false, 1, 0.8), place(true, 1, 0.5)]),
            shell("e", tab: "t", [place(true, 2, 0.2)]),
        ]
        let (top, panes) = try layOut(PaneTree(kept))
        for pane in kept {
            let name = pane.session ?? pane.cwd
            let way = PanePlace.way(to: try XCTUnwrap(panes[name]), in: top)
            XCTAssertEqual(way.map(\.vertical), pane.places.map(\.vertical), name)
            XCTAssertEqual(way.map(\.index), pane.places.map(\.index), name)
            for (now, before) in zip(way, pane.places) {
                XCTAssertEqual(now.share, before.share, accuracy: 0.02, name)
            }
        }
        XCTAssertEqual(PanePlace.way(to: top, in: top), [])
    }
}
