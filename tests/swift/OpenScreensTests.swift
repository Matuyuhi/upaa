import XCTest
@testable import UpaaKit

/// The screens of the open tabs that are on the disk while upaa runs (#511).
@MainActor
final class OpenScreensTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-open-\(UUID().uuidString)")
    private lazy var closed = ClosedTabs(days: 1, folder: folder)
    private lazy var screens = OpenScreens(in: closed)
    private let start = Date()

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// A tab with a pane for each script, which has printed ready.
    private func open(_ scripts: String...) throws -> OpenTab {
        let id = UUID()
        let sessions = try scripts.map { script in
            let session = try XCTUnwrap(TerminalSession(cols: 80, rows: 24, command: script))
            XCTAssertTrue(session.waitForText("ready"), script)
            return session
        }
        let panes = sessions.indices.map { index in
            LastPane(session: nil, cwd: "/tmp", colors: TabColors(), window: 0, tab: id.uuidString, index: index, places: [])
        }
        return OpenTab(id: id, title: "a", panes: panes, pane: panes[0], sessions: sessions)
    }

    private func file(of tab: OpenTab) -> URL { folder.appendingPathComponent(tab.id.uuidString) }
    private func saved(_ tab: OpenTab) -> String { (try? String(contentsOf: file(of: tab), encoding: .utf8)) ?? "" }
    private var files: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    /// Waits until what was to be written by now is: a tab's file comes after those of the tabs before it.
    @discardableResult
    private func finishWriting(beside tabs: OpenTab...) throws -> OpenTab {
        let last = try open("printf ready; read _")
        screens.write(tabs + [last], now: start)
        wait(for: "file of the last tab") { saved(last).contains("ready") }
        return last
    }

    func testAfterACrashTheNextLaunchHasThem() throws {
        let tab = try open("echo left; printf ready; read _", "echo right; printf ready; read _")
        screens.write([tab], now: start)
        wait(for: "file") { closed.hasFile(tab.id) }
        XCTAssertEqual(closed.tabs.count, 0, "an open tab is not in File > Recent Tabs")
        let taken = try XCTUnwrap(ClosedTabs(days: 1, folder: folder).take(tab.id))
        let texts = taken.screens.map { String(decoding: $0, as: UTF8.self) }
        XCTAssertEqual(texts.map { $0.contains("left") }, [true, false])
        XCTAssertEqual(texts.map { $0.contains("right") }, [false, true])
    }

    func testATabIsWrittenAgainOnlyOnceItChangedOrItsFileIsOld() throws {
        let tab = try open("echo first; printf ready; read _; printf more; read _")
        let session = tab.sessions[0]
        /// Puts something else in the file, and says whether it is written over at the next time.
        func isWritten(at now: Date) throws -> Bool {
            try Data("untouched".utf8).write(to: file(of: tab))
            screens.write([tab], now: now)
            try finishWriting(beside: tab)
            return saved(tab) != "untouched"
        }
        try finishWriting(beside: tab)
        XCTAssertTrue(saved(tab).contains("first"))
        XCTAssertFalse(try isWritten(at: start))
        session.write("\n")
        XCTAssertTrue(session.waitForText("more"))
        XCTAssertTrue(try isWritten(at: start))
        XCTAssertTrue(saved(tab).contains("more"))
        XCTAssertFalse(try isWritten(at: start.addingTimeInterval(OpenScreens.oldest - 1)))
        // Cmd-K, which some shells print nothing for.
        XCTAssertTrue(session.clear())
        XCTAssertTrue(try isWritten(at: start))
        XCTAssertFalse(saved(tab).contains("first"))
        XCTAssertTrue(try isWritten(at: start.addingTimeInterval(OpenScreens.oldest)))
    }

    func testATabIsLeftAloneWhileAProgramAsksForAPassword() throws {
        let tab = try open("stty -echo; printf ready; read _; stty echo; printf done; read _")
        try finishWriting(beside: tab)
        XCTAssertFalse(closed.hasFile(tab.id))
        tab.sessions[0].write("secret\n")
        XCTAssertTrue(tab.sessions[0].waitForText("done"))
        try finishWriting(beside: tab)
        XCTAssertTrue(saved(tab).contains("done"))
        XCTAssertFalse(saved(tab).contains("secret"))
    }

    func testWithNoRetentionNothingIsWrittenAndWhatWasIsDeleted() throws {
        let tab = try finishWriting()
        closed.days = 0
        XCTAssertEqual(files, [])
        screens.write([tab], now: start)
        closed.days = 1
        let later = try finishWriting()
        XCTAssertEqual(files, [later.id.uuidString])
    }

    func testATabThatClosesMeanwhileKeepsItsLastScreen() throws {
        let tab = try open("printf ready; read _")
        screens.write([tab], now: start)
        closed.add(id: tab.id, title: "closed", index: 0, screens: [Array("last".utf8)], panes: tab.panes, pane: tab.pane)
        let other = try finishWriting()
        XCTAssertEqual(files, [tab, other].map(\.id.uuidString).sorted())
        XCTAssertEqual(closed.tabs.map(\.title), ["closed"])
        XCTAssertTrue(saved(tab).hasSuffix("last"))
    }

    func testTheFileOfATabThatEndedWithoutBeingKeptIsDeleted() throws {
        try finishWriting()
        screens.write([], now: start)
        XCTAssertEqual(files, [])
    }
}
