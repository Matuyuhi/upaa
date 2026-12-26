import XCTest
@testable import UpaaKit

/// The files of the closed tabs: who can read them, which ones count, and when they are deleted.
@MainActor
final class ClosedTabsFilesTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-closed-\(UUID().uuidString)")
    private let day: TimeInterval = 24 * 60 * 60

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// As a launch makes it.
    private func launch(days: Int = 1, openElsewhere: Set<UUID> = []) -> ClosedTabs {
        ClosedTabs(days: days, folder: folder, openElsewhere: openElsewhere)
    }

    private func add(_ title: String, to closed: ClosedTabs) {
        let id = UUID()
        let pane = LastPane(session: nil, cwd: "/tmp", colors: TabColors(), window: 0, tab: id.uuidString, index: 0, places: [])
        closed.add(id: id, title: title, index: 0, screens: [Array("screen".utf8)], panes: [pane], pane: pane)
    }

    /// The file of a tab that closed so long ago, under its name.
    @discardableResult
    private func keep(_ title: String, closed ago: TimeInterval) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tab = ClosedTabs.Tab(id: UUID(), title: title, cwd: "/tmp", closed: Date(timeIntervalSinceNow: -ago), index: 0,
                                 claude: nil, colors: nil, lengths: nil, pane: nil, panes: nil)
        try (JSONEncoder().encode(tab) + Data("\nscreen".utf8)).write(to: folder.appendingPathComponent(tab.id.uuidString))
        return tab.id.uuidString
    }

    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    private func mode(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    /// A screen can hold secrets.
    func testOnlyTheUserCanReadTheFolderAndTheFiles() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o755])
        add("a", to: launch())
        XCTAssertEqual(try mode(folder), 0o700)
        XCTAssertEqual(try mode(folder.appendingPathComponent(XCTUnwrap(files.first))), 0o600)
    }

    /// A title is whatever a program set, and a line break ends the file's first line.
    func testATitleWithALineBreakDoesNotCutTheFile() throws {
        add("two\nlines", to: launch())
        let taken = try XCTUnwrap(launch().take())
        XCTAssertEqual(taken.tab.title, "two\nlines")
        XCTAssertTrue(try XCTUnwrap(taken.screens.first).starts(with: Array("screen".utf8)))
    }

    func testDamagedFilesAreDeletedAndTheOthersStay() throws {
        let good = try keep("good", closed: 0)
        let copy = try Data(contentsOf: folder.appendingPathComponent(good))
        for (name, data) in [
            ("empty", Data()),
            ("no end of the first line", Data(copy.prefix(20))),
            ("not JSON", Data("{\n".utf8)),
            // Another tab's: the name says which tab a file is.
            (UUID().uuidString, copy),
        ] {
            try data.write(to: folder.appendingPathComponent(name))
        }
        XCTAssertEqual(launch().tabs.map(\.title), ["good"])
        XCTAssertEqual(files, [good])
    }

    func testATabIsDeletedOnceItIsOlderThanTheDays() throws {
        let kept = try keep("under two days", closed: 2 * day - 60)
        try keep("over two days", closed: 2 * day + 60)
        XCTAssertEqual(launch(days: 2).tabs.map(\.title), ["under two days"])
        XCTAssertEqual(files, [kept])
    }

    func testTheOldestIsDeletedPastTheLimit() {
        let closed = launch()
        for number in 0...ClosedTabs.limit { add("\(number)", to: closed) }
        XCTAssertEqual(closed.tabs.map(\.title), (1...ClosedTabs.limit).reversed().map { "\($0)" })
        XCTAssertEqual(files, closed.tabs.map(\.id.uuidString).sorted())
    }

    /// Two running at the same time have the same folder (#589).
    func testTheFilesOfAnotherUpaaStay() {
        let closed = launch(), other = launch()
        add("a", to: closed)
        add("b", to: other)
        XCTAssertEqual(files.count, 2)
        XCTAssertEqual(closed.take()?.screens.count, 1)
    }

    func testATabOpenInAnotherUpaaIsNotListedAndItsFileStays() throws {
        let open = try keep("open there", closed: 0), closed = try keep("closed", closed: 0)
        XCTAssertEqual(try launch(openElsewhere: [XCTUnwrap(UUID(uuidString: open))]).tabs.map(\.title), ["closed"])
        XCTAssertEqual(files, [open, closed].sorted())
    }

    func testTurningTheDaysToNoneDeletesWhatWasKept() throws {
        try keep("earlier launch", closed: 0)
        let closed = launch()
        add("a", to: closed)
        closed.days = 0
        XCTAssertEqual(files, [])
        XCTAssertEqual(closed.tabs.count, 0)
    }

    func testClearingDeletesEveryFile() {
        let closed = launch()
        add("a", to: closed)
        add("b", to: closed)
        closed.clear(nil)
        XCTAssertEqual(files, [])
        XCTAssertNil(closed.take())
    }
}
