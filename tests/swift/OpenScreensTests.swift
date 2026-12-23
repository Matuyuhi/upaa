import XCTest
@testable import UpaaKit

/// The screens of the open tabs that are on the disk while upaa runs (#511).
@MainActor
final class OpenScreensTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-open-\(UUID().uuidString)")
    private lazy var closed = ClosedTabs(days: 1, folder: folder, openElsewhere: [])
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

    /// Writes what is due, and waits until that is done.
    private func write(_ tabs: OpenTab..., at now: Date? = nil) {
        screens.write(tabs, now: now ?? start)
        finishWriting()
    }

    private func finishWriting() {
        let finished = expectation(description: "what was to be written is")
        ClosedTabs.writing.async { DispatchQueue.main.async { finished.fulfill() } }
        wait(for: [finished], timeout: 20)
    }

    func testAfterACrashTheNextLaunchHasThem() throws {
        let tab = try open("echo left; printf ready; read _", "echo right; printf ready; read _")
        write(tab)
        XCTAssertEqual(closed.tabs.count, 0, "an open tab is not in File > Recent Tabs")
        let taken = try XCTUnwrap(ClosedTabs(days: 1, folder: folder, openElsewhere: []).take(tab.id))
        let texts = taken.screens.map { String(decoding: $0, as: UTF8.self) }
        XCTAssertEqual(texts.map { $0.contains("left") }, [true, false])
        XCTAssertEqual(texts.map { $0.contains("right") }, [false, true])
    }

    func testATabIsWrittenAgainOnlyOnceItChangedOrItsFileIsOld() throws {
        let tab = try open("echo first; printf ready; read _; printf more; read _")
        let session = tab.sessions[0]
        /// Puts something else in the file, and says whether it is written over the next time.
        func isWritten(_ tab: OpenTab, at now: Date? = nil) throws -> Bool {
            try Data("untouched".utf8).write(to: file(of: tab))
            write(tab, at: now)
            return saved(tab) != "untouched"
        }
        write(tab)
        XCTAssertTrue(saved(tab).contains("first"))
        XCTAssertFalse(try isWritten(tab))
        session.write("\n")
        XCTAssertTrue(session.waitForText("more"))
        XCTAssertTrue(try isWritten(tab))
        XCTAssertTrue(saved(tab).contains("more"))
        // Cmd-K, which some shells print nothing for.
        XCTAssertTrue(session.clear())
        XCTAssertTrue(try isWritten(tab))
        XCTAssertFalse(saved(tab).contains("first"))
        let red = LastPane(session: nil, cwd: "/tmp", colors: TabColors(text: .red), window: 0, tab: tab.id.uuidString, index: 0,
                           places: [])
        let painted = OpenTab(id: tab.id, title: "a", panes: [red], pane: red, sessions: tab.sessions)
        XCTAssertTrue(try isWritten(painted))
        XCTAssertFalse(try isWritten(painted, at: start.addingTimeInterval(OpenScreens.oldest - 1)))
        XCTAssertTrue(try isWritten(painted, at: start.addingTimeInterval(OpenScreens.oldest)))
    }

    func testATabIsLeftAloneWhileAProgramAsksForAPassword() throws {
        let tab = try open("stty -echo; printf ready; read _; stty echo; printf done; read _")
        write(tab)
        XCTAssertFalse(closed.hasFile(tab.id))
        tab.sessions[0].write("secret\n")
        XCTAssertTrue(tab.sessions[0].waitForText("done"))
        write(tab)
        XCTAssertTrue(saved(tab).contains("done"))
        XCTAssertFalse(saved(tab).contains("secret"))
    }

    func testWithNoRetentionNothingIsWrittenAndWhatWasIsDeleted() throws {
        let tab = try open("printf ready; read _")
        write(tab)
        closed.days = 0
        XCTAssertEqual(files, [])
        write(tab)
        XCTAssertEqual(files, [])
        closed.days = 1
        write(tab)
        XCTAssertEqual(files, [tab.id.uuidString])
    }

    /// Or a screen erased since would stay in the file.
    func testWhatCouldNotBeWrittenIsWrittenTheNextTime() throws {
        let tab = try open("printf ready; read _; printf more; read _")
        write(tab)
        tab.sessions[0].write("\n")
        XCTAssertTrue(tab.sessions[0].waitForText("more"))
        // A file where the folder should be.
        let aside = folder.appendingPathExtension("aside")
        defer { try? FileManager.default.removeItem(at: aside) }
        try FileManager.default.moveItem(at: folder, to: aside)
        try Data().write(to: folder)
        write(tab)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: aside, to: folder)
        XCTAssertFalse(saved(tab).contains("more"))
        write(tab)
        XCTAssertTrue(saved(tab).contains("more"))
    }

    func testAnotherTabClosingMeanwhileLeavesTheNewFile() throws {
        let tab = try open("printf ready; read _"), other = try open("printf ready; read _")
        screens.write([tab, other], now: start)
        // The new files are there under other names, and the main thread puts them in place after this.
        ClosedTabs.writing.sync {}
        close(other)
        finishWriting()
        XCTAssertTrue(saved(tab).contains("ready"))
    }

    func testATabThatClosesMeanwhileKeepsItsLastScreen() throws {
        let tab = try open("printf ready; read _")
        screens.write([tab], now: start)
        close(tab)
        finishWriting()
        XCTAssertEqual(files, [tab.id.uuidString])
        XCTAssertEqual(closed.tabs.map(\.id), [tab.id])
        XCTAssertTrue(saved(tab).hasSuffix("last"))
    }

    func testTheFileOfATabThatEndedWithoutBeingKeptIsDeleted() throws {
        write(try open("printf ready; read _"))
        write()
        XCTAssertEqual(files, [])
    }

    /// As the window does, with this as its last screen.
    private func close(_ tab: OpenTab) {
        closed.add(id: tab.id, title: tab.title, index: 0, screens: [Array("last".utf8)], panes: tab.panes, pane: tab.pane)
    }
}
