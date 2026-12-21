import CUpaaCore
import XCTest
@testable import UpaaKit

/// What Claude Code says it is doing (OSC 7501).
final class ClaudeReportTests: XCTestCase {
    private func report(_ status: Int, need: Int = UPAA_NEED_UNSAID, app: String = "claude-code",
                        message: String = "") -> ClaudeReport? {
        ClaudeReport(TerminalSession.Status(status: UInt8(status), need: UInt8(need), app: app, message: message))
    }

    func testStatuses() {
        XCTAssertEqual(report(UPAA_STATUS_WORKING)?.status, .working)
        XCTAssertEqual(report(UPAA_STATUS_BLOCKED)?.status, .asking)
        for over in [UPAA_STATUS_IDLE, UPAA_STATUS_DONE, UPAA_STATUS_FAILED] {
            XCTAssertEqual(report(over)?.status, .idle, "a turn done or failed is over")
        }
    }

    func testTakenOffOrAnotherProgramIsNone() {
        XCTAssertNil(report(UPAA_STATUS_CLEAR))
        XCTAssertNil(report(UPAA_STATUS_WORKING, app: "codex"))
        XCTAssertNil(report(UPAA_STATUS_WORKING, app: ""))
    }

    func testWhatItAsksFor() {
        let blocked = UPAA_STATUS_BLOCKED
        XCTAssertEqual(report(blocked, need: UPAA_NEED_PERMISSION)?.need, .permission)
        XCTAssertEqual(report(blocked, need: UPAA_NEED_ANSWER)?.need, .answer)
        XCTAssertEqual(report(blocked, need: UPAA_NEED_LOGIN)?.need, .login)
        XCTAssertEqual(report(blocked, need: UPAA_NEED_UNSAID)?.need, .unsaid)
    }

    func testTheLineOnlyWhileItAsks() {
        let asking = report(UPAA_STATUS_BLOCKED, need: UPAA_NEED_PERMISSION, message: "Run zig build test?")
        XCTAssertEqual(asking?.message, "Run zig build test?")
        let working = report(UPAA_STATUS_WORKING, need: UPAA_NEED_PERMISSION, message: "Run zig build test?")
        XCTAssertEqual(working?.message, "")
        XCTAssertEqual(working?.need, .unsaid)
    }

    func testInvisibleFormattingIsTakenOut() {
        // A change of direction (U+202E) could make the line read as something else.
        let asking = report(UPAA_STATUS_BLOCKED, message: "rm \u{202E}txt.exe\u{200B} -rf 日本語")
        XCTAssertEqual(asking?.message, "rm txt.exe -rf 日本語")
    }
}

/// What Claude Code keeps in its config folder: its status file per process, and its transcripts.
final class ClaudeCodeTests: XCTestCase {
    /// ClaudeCode reads CLAUDE_CONFIG_DIR once, so every test of this class shares one folder, emptied between them.
    private static let config = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-claude-\(UUID().uuidString)")
    private var config: URL { Self.config }
    private var work: URL!

    override class func setUp() {
        super.setUp()
        setenv("CLAUDE_CONFIG_DIR", config.path, 1)
    }

    override func setUpWithError() throws {
        try? FileManager.default.removeItem(at: config)
        try FileManager.default.createDirectory(at: config.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        // The folders Claude Code works in must exist for the past sessions.
        work = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-work-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: config)
        try? FileManager.default.removeItem(at: work)
    }

    /// The process the tests' status files are for. Only the tests' own folder is read, so no real process is.
    private let pid: Int32 = 4242

    private func status(_ json: String) throws {
        try json.write(to: config.appendingPathComponent("sessions/\(pid).json"), atomically: true, encoding: .utf8)
    }

    /// The folder Claude Code keeps a project's transcripts in: the folder's path with each character other than an
    /// ASCII letter or digit made "-".
    private func project(_ folder: String) -> URL {
        config.appendingPathComponent("projects/" + String(folder.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }))
    }

    private func transcript(_ session: String, started folder: String, _ lines: [String], newline: Bool = true) throws -> URL {
        let url = project(folder).appendingPathComponent("\(session).jsonl")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + (newline ? "\n" : "")).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func entry(cwd: String) -> String {
        #"{"type":"user","cwd":"\#(cwd)","message":{"role":"user","content":"hi"}}"#
    }

    private let session = "11111111-1111-4111-8111-111111111111"

    func testNoFileIsNoClaudeCode() {
        XCTAssertNil(ClaudeCode(pid: pid))
    }

    func testABrokenFileIsNoClaudeCode() throws {
        try status("{not json")
        XCTAssertNil(ClaudeCode(pid: pid))
    }

    func testStatus() throws {
        for (said, expected) in [("busy", ClaudeStatus.working), ("waiting", .asking), ("idle", .idle), ("other", .idle)] {
            try status(#"{"status":"\#(said)"}"#)
            XCTAssertEqual(ClaudeCode(pid: pid)?.status, expected, said)
        }
    }

    func testWithoutATranscriptItIsWhereItStartedAndHasNoSession() throws {
        try status(#"{"status":"busy","sessionId":"\#(session)","cwd":"\#(work.path)"}"#)
        let claude = try XCTUnwrap(ClaudeCode(pid: pid))
        XCTAssertEqual(claude.directory, work.path)
        XCTAssertNil(claude.session, "a session with no message has nothing to resume")
    }

    func testTheTranscriptsLastFolderIsWhereItWorks() throws {
        let tree = work.appendingPathComponent(".worktrees/fix").path
        _ = try transcript(session, started: work.path, [entry(cwd: work.path), entry(cwd: tree)])
        try status(#"{"status":"busy","sessionId":"\#(session)","cwd":"\#(work.path)"}"#)
        let claude = try XCTUnwrap(ClaudeCode(pid: pid))
        XCTAssertEqual(claude.directory, tree)
        XCTAssertEqual(claude.session, session)
    }

    func testTheNextReadTakesWhatWasAddedAndNotAHalfWrittenLine() throws {
        let url = try transcript(session, started: work.path, [entry(cwd: work.path)])
        try status(#"{"status":"busy","sessionId":"\#(session)","cwd":"\#(work.path)"}"#)
        let first = try XCTUnwrap(ClaudeCode(pid: pid))

        // A line Claude Code is still writing, cut inside its folder: the start of the folder is not taken.
        let other = work.appendingPathComponent("subfolder").path
        let line = entry(cwd: other)
        let cut = line.index(try XCTUnwrap(line.range(of: other)).upperBound, offsetBy: -3)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line[..<cut].utf8))
        let half = try XCTUnwrap(ClaudeCode(pid: pid, after: first))
        XCTAssertEqual(half.directory, work.path)

        // The rest of the line: read again whole.
        try handle.write(contentsOf: Data((line[cut...] + "\n").utf8))
        try handle.close()
        XCTAssertEqual(ClaudeCode(pid: pid, after: half)?.directory, other)
    }

    func testANewSessionReadsItsOwnTranscript() throws {
        _ = try transcript(session, started: work.path, [entry(cwd: work.path + "/old")])
        try status(#"{"status":"busy","sessionId":"\#(session)","cwd":"\#(work.path)"}"#)
        let first = try XCTUnwrap(ClaudeCode(pid: pid))
        let next = "22222222-2222-4222-8222-222222222222"
        _ = try transcript(next, started: work.path, [entry(cwd: work.path + "/new")])
        try status(#"{"status":"busy","sessionId":"\#(next)","cwd":"\#(work.path)"}"#)
        let claude = try XCTUnwrap(ClaudeCode(pid: pid, after: first))
        XCTAssertEqual(claude.session, next)
        XCTAssertEqual(claude.directory, work.path + "/new")
    }

    func testResumeTakesOnlyASessionsOwnShape() {
        XCTAssertEqual(ClaudeCode.command(), "claude")
        XCTAssertEqual(ClaudeCode.command(resuming: session), "claude --resume \(session)")
        XCTAssertEqual(ClaudeCode.command(resuming: "x; rm -rf ~"), "claude", "a session is typed into the shell")
        XCTAssertEqual(ClaudeCode.command(resuming: ""), "claude")
    }

    func testPastSessionsNewestFirstWithTheirNames() throws {
        let renamed = "11111111-1111-4111-8111-111111111111"
        let beside = "22222222-2222-4222-8222-222222222222"
        let titled = "33333333-3333-4333-8333-333333333333"
        let prompted = "44444444-4444-4444-8444-444444444444"
        let urls = [
            try transcript(renamed, started: work.path, [entry(cwd: work.path), #"{"type":"ai-title","aiTitle":"Fix the release build"}"#,
                                                          #"{"type":"custom-title","customTitle":"Release checklist"}"#]),
            try transcript(beside, started: work.path, [entry(cwd: work.path), #"{"type":"ai-title","aiTitle":"Tidy the docs"}"#]),
            try transcript(titled, started: work.path, [entry(cwd: work.path), #"{"type":"ai-title","aiTitle":"Tab list spacing"}"#]),
            try transcript(prompted, started: work.path, [entry(cwd: work.path), #"{"type":"summary","lastPrompt":"look at this"}"#]),
        ]
        let folder = project(work.path).appendingPathComponent(beside)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #"{"customTitle":"Docs for 1.0"}"#.write(to: folder.appendingPathComponent("custom-title.json"), atomically: true, encoding: .utf8)
        for (age, url) in urls.enumerated() {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600 * Double(age + 1))],
                                                  ofItemAtPath: url.path)
        }

        let past = ClaudeCode.pastSessions(limit: 10)
        XCTAssertEqual(past.map(\.session), [renamed, beside, titled, prompted])
        XCTAssertEqual(past.map(\.title), ["Release checklist", "Docs for 1.0", "Tab list spacing", "look at this"])
        XCTAssertEqual(Set(past.map(\.folder)), [work.path])
        XCTAssertEqual(ClaudeCode.pastSessions(limit: 2).count, 2)
        XCTAssertEqual(ClaudeCode.recentFolders(limit: 5), [work.path])
    }

    func testPastSessionsLeaveOutFoldersGoneAndFilesThatAreNoSession() throws {
        let gone = work.appendingPathComponent("gone").path
        _ = try transcript(session, started: gone, [entry(cwd: gone)])
        _ = try transcript("notes", started: work.path, [entry(cwd: work.path)])
        XCTAssertEqual(ClaudeCode.pastSessions(limit: 10).map(\.session), [])
        XCTAssertEqual(ClaudeCode.recentFolders(limit: 5), [work.path], "a folder only needs to exist to be recent")
    }
}
