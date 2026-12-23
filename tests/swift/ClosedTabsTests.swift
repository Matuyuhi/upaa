import XCTest
@testable import UpaaKit

/// The tabs kept for File > Recent Tabs and for the next launch, and their files.
@MainActor
final class ClosedTabsTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-closed-\(UUID().uuidString)")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// As a launch makes it.
    private func launch(days: Int = 1) -> ClosedTabs { ClosedTabs(days: days, folder: folder, openElsewhere: []) }

    private func add(_ title: String, to closed: ClosedTabs, screens: [String] = ["screen"], pane: Int = 0) -> UUID {
        let id = UUID()
        let panes = screens.indices.map { index in
            LastPane(session: nil, cwd: "/\(title)", colors: TabColors(text: .red), window: 0, tab: id.uuidString, index: index,
                     places: [])
        }
        closed.add(id: id, title: title, index: 0, screens: screens.map { Array($0.utf8) }, panes: panes, pane: panes[pane])
        return id
    }

    /// What shows above each pane, up to the line that says when the tab closed.
    private func text(_ screens: [[UInt8]]) -> [String] {
        screens.map { String(decoding: $0, as: UTF8.self).components(separatedBy: "\u{1b}[0m\r\n")[0] }
    }

    private var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    // MARK: Opening again

    func testEachPaneGetsItsOwnScreenAfterALaunch() throws {
        let id = add("a", to: launch(), screens: ["left\r\n", "", "日本語"], pane: 2)
        let taken = try XCTUnwrap(launch().take(id))
        XCTAssertEqual(text(taken.screens), ["left\r\n", "", "日本語"])
        XCTAssertEqual(taken.tab.pane, 2)
        XCTAssertEqual(taken.tab.cwd, "/a")
        XCTAssertEqual(taken.tab.colors, TabColors(text: .red))
    }

    func testATabOpensAgainOnlyOnce() {
        let closed = launch()
        let id = add("a", to: closed)
        var taken: [UUID] = []
        closed.onTake = { tab, screens in taken.append(contentsOf: screens.map { _ in tab.id }) }
        XCTAssertNotNil(closed.take(id))
        XCTAssertNil(closed.take(id))
        XCTAssertEqual(taken, [id], "the button for the last time's tabs is told")
        XCTAssertEqual(files, [])
        XCTAssertNil(launch().take(id))
    }

    func testWithoutANameTheNewestOpens() {
        let closed = launch()
        for title in ["a", "b"] { _ = add(title, to: closed) }
        XCTAssertEqual(closed.take()?.tab.title, "b")
        XCTAssertEqual(closed.take()?.tab.title, "a")
        XCTAssertNil(closed.take())
    }

    // MARK: What is left on disk

    func testWithNoRetentionNoScreenIsWritten() {
        let closed = launch(days: 0)
        let id = add("a", to: closed)
        XCTAssertEqual(files, [])
        XCTAssertNil(launch(days: 0).take(id))
        XCTAssertEqual(closed.take(id).map { text($0.screens) }, ["screen"], "kept until upaa quits")
    }

    /// A file written before every pane's screen was kept has the one screen and does not say how long it is.
    func testAFileWithOneScreenOpens() throws {
        let id = UUID()
        try write(#"{"id":"\#(id)","title":"a","cwd":"/a","closed":\#(Date().timeIntervalSinceReferenceDate),"index":0}"#, id)
        XCTAssertEqual(launch().take(id).map { text($0.screens) }, ["old screen"])
    }

    func testDamagedLengthsShowWhatIsThere() throws {
        for (lengths, screens) in [("[]", []), ("[-1,3]", ["", "old"]), ("[3,99,1]", ["old", " screen", ""])] as [(String, [String])] {
            let id = UUID()
            let closed = Date().timeIntervalSinceReferenceDate
            try write(#"{"id":"\#(id)","title":"a","cwd":"/a","closed":\#(closed),"index":0,"lengths":\#(lengths),"pane":7}"#, id)
            XCTAssertEqual(launch().take(id).map { text($0.screens) }, screens, lengths)
        }
    }

    private func write(_ header: String, _ id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try (header + "\nold screen").write(to: folder.appendingPathComponent(id.uuidString), atomically: true, encoding: .utf8)
    }
}
