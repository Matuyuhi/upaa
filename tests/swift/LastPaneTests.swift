import AppKit
import XCTest
@testable import UpaaKit

/// The panes kept for the next launch, and the splits their tabs open again with (#383).
@MainActor
final class LastPaneTests: XCTestCase {
    private let size = NSSize(width: 1000, height: 600)

    private func session(_ name: String, tab: String? = "t", _ places: [PanePlace] = []) -> LastPane {
        LastPane(session: name, cwd: "/tmp/\(name)", colors: TabColors(text: .red), tab: tab, places: places)
    }

    /// A shell beside a session, in the folder.
    private func shell(_ folder: String, tab: String? = "t", _ places: [PanePlace]) -> LastPane {
        LastPane(session: nil, cwd: folder, colors: TabColors(), tab: tab, places: places)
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
        tree.size(top)
        return (top, panes)
    }

    // MARK: The record

    func testAnEntryComesBackAsItWasKept() throws {
        let kept = session("a", [place(true, 1, 0.25), place(false, 0, 0.5)])
        let back = try XCTUnwrap(LastPane(entries: kept.entries))
        XCTAssertEqual(back.session, "a")
        XCTAssertEqual(back.cwd, "/tmp/a")
        XCTAssertEqual(back.colors, TabColors(text: .red))
        XCTAssertEqual(back.tab, "t")
        XCTAssertEqual(back.places, kept.places)
        XCTAssertEqual(back.entries, kept.entries)
    }

    func testATabWithOnePaneIsKeptAsBeforeTheSplits() {
        XCTAssertEqual(session("a").entries, ["session": "a", "cwd": "/tmp/a", "text-color": "red"])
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
            XCTAssertNil(back?.tab, places)
        }
    }

    /// Only its folder and its place: nothing says what ran in it, so nothing can run again.
    func testAShellIsKeptWithoutWhatRanInIt() throws {
        let entries = shell("/a", [place(true, 1, 0.5)]).entries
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

    func testATabWithShellsOnlyDoesNotOpen() {
        let left = [place(true, 0, 0.5)], right = [place(true, 1, 0.5)]
        let kept = [shell("/alone", tab: nil, []), shell("/x", tab: "x", left), shell("/y", tab: "x", right),
                    session("a", left), shell("/b", right)]
        XCTAssertEqual(names(LastPane.byTab(kept)), [["a", "/b"]])
        // Nor one whose sessions run again already, or have no folder.
        XCTAssertEqual(names(LastPane.left(of: kept, running: ["a"])), [])
        XCTAssertEqual(names(LastPane.left(of: kept, running: [], exists: { $0 != "/tmp/a" })), [])
    }

    func testAShellWhoseFolderIsGoneOpensInTheFolderOfItsTabsFirstSession() {
        let kept = [shell("/gone", [place(true, 0, 0.2)]), shell("/here", [place(true, 1, 0.2)]),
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
            shell("e", [place(true, 2, 0.2)]),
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
