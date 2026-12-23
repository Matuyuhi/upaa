import XCTest
@testable import UpaaKit

/// Opening several closed tabs at once: which ones can open, their order, and that none is lost.
@MainActor
final class ClosedTabsSeveralTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-closed-\(UUID().uuidString)")
    private lazy var closed = ClosedTabs(days: 1, folder: folder, openElsewhere: [])

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Closes a tab with a pane for each session (nil for a shell), of which the first gets the keyboard.
    private func close(_ name: String, at index: Int, sessions: [String?] = [nil]) {
        let id = UUID()
        let panes = sessions.enumerated().map { place, session in
            LastPane(session: session, cwd: "/\(name)", colors: TabColors(text: .red), window: 0, tab: id.uuidString, index: place,
                     places: sessions.count > 1 ? [PanePlace(vertical: true, index: place, share: 0.5)] : [])
        }
        closed.add(id: id, title: name, index: index, screens: panes.map { Array("\(name)\($0.index)".utf8) }, panes: panes,
                   pane: panes[0])
    }

    private func ids(_ names: String) -> Set<UUID> {
        Set(closed.tabs.filter { names.contains($0.title) }.map(\.id))
    }

    private func taken(_ names: String, running: Set<String> = []) -> String {
        closed.take(ids(names), running: running).map { String($0[0].cwd.dropFirst()) }.joined()
    }

    private var left: String { closed.tabs.map(\.title).joined() }

    /// However the tabs a, b, c, d of a window were closed: one by one in each order, or the last with the window, whose
    /// tabs are all kept at the first place.
    func testTheyComeBackInTheOrderTheyHad() {
        for order in ["abcd", "dcba", "bcda", "cbad", "acbd", "dabc"] {
            for chosen in ["abcd", "bd", "ac", "cd"] {
                for alone in 0...order.count {
                    var open = Array("abcd")
                    for name in order.prefix(alone) {
                        close(String(name), at: open.firstIndex(of: name)!)
                        open.removeAll { $0 == name }
                    }
                    for name in open { close(String(name), at: 0) }
                    XCTAssertEqual(taken(chosen), chosen, "\(alone) of \(order) closed alone")
                    closed.clear(nil)
                }
            }
        }
    }

    func testADamagedPlaceStillOpens() {
        for index in [Int.max, Int.min, -1] {
            close("a", at: index)
            close("b", at: index)
            XCTAssertEqual(taken("ab").count, 2)
        }
    }

    func testASessionOpensInOneTabOnly() {
        close("a", at: 0, sessions: ["one"])
        close("b", at: 0, sessions: ["two"])
        close("c", at: 0, sessions: ["one"])
        close("d", at: 0)
        XCTAssertEqual(closed.openable(running: []).map(\.title), ["d", "c", "b"], "the newest of those with one session")
        XCTAssertEqual(closed.openable(running: ["one"]).map(\.title), ["d", "b"])
        XCTAssertEqual(closed.openable(running: ["one", "two"]).map(\.title), ["d"])
        // One began in another window while the list showed: its tab stays closed.
        XCTAssertEqual(taken("bd", running: ["two"]), "d")
        XCTAssertEqual(left, "cba")
    }

    func testASessionBesideTheOneWithTheKeyboardCountsToo() {
        close("a", at: 0, sessions: [nil, "one"])
        close("b", at: 0, sessions: ["two", "three"])
        XCTAssertEqual(closed.openable(running: ["one"]).map(\.title), ["b"])
        XCTAssertEqual(closed.openable(running: ["three"]).map(\.title), ["a"])
    }

    func testATabThatIsNotThereAnyMoreIsLeftOut() {
        for name in ["a", "b", "c"] { close(name, at: 0) }
        let chosen = ids("abc")
        _ = closed.take(ids("b").first)
        XCTAssertEqual(closed.take(chosen, running: []).map { $0[0].cwd }, ["/a", "/c"])
        XCTAssertEqual(left, "")
    }

    /// A window that cannot open one takes no more, and those after it are still closed tabs.
    func testATabIsTakenOnlyWhenItIsAskedFor() {
        for name in ["a", "b", "c"] { close(name, at: 0) }
        for panes in closed.take(ids("abc"), running: []) {
            XCTAssertEqual(panes[0].cwd, "/a")
            break
        }
        XCTAssertEqual(left, "cb")
    }

    // MARK: The panes

    func testASplitTabHasEachPaneWithItsScreenAndPlace() throws {
        close("a", at: 0, sessions: ["one", nil])
        closed = ClosedTabs(days: 1, folder: folder, openElsewhere: [])
        let panes = try XCTUnwrap(closed.take(ids("a"), running: []).first { _ in true })
        XCTAssertEqual(panes.map(\.session), ["one", nil])
        XCTAssertEqual(panes.map { $0.places.map(\.index) }, [[0], [1]])
        XCTAssertEqual(panes.map(\.focused), [true, false])
        for (index, pane) in panes.enumerated() {
            XCTAssertTrue(pane.screen.starts(with: Array("a\(index)".utf8)))
            XCTAssertEqual(pane.colors, TabColors(text: .red))
        }
    }

    /// A file from before the panes were kept, and one whose panes cannot be read.
    func testATabWithoutItsPanesOpensTheOne() throws {
        for panes in [nil, [], [["session": "one"]]] as [[[String: String]]?] {
            let tab = ClosedTabs.Tab(id: UUID(), title: "a", cwd: "/a", closed: Date(), index: 0, claude: "one",
                                     colors: TabColors(text: .red), lengths: [1, 1], pane: 1, panes: panes)
            let opened = tab.panesToOpen(with: [[1], [2]])
            XCTAssertEqual(opened.map(\.cwd), ["/a"])
            XCTAssertEqual(opened.map(\.session), ["one"])
            XCTAssertEqual(opened.map(\.screen), [[2]])
            XCTAssertEqual(opened.map(\.colors), [TabColors(text: .red)])
        }
    }
}
