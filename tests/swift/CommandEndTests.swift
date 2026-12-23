import XCTest
@testable import UpaaKit

/// How a command that ended is named, and when its tab says how it did.
final class CommandEndTests: XCTestCase {
    private func end(_ typed: String = "make", code: Int = 0, ran: TimeInterval = 60) -> CommandEnd {
        CommandEnd(typed: typed, code: code, ran: ran)
    }

    func testTheNameIsTheFirstProgramOfTheLine() {
        for (typed, name) in [
            ("make", "make"), ("  zig build test", "zig"), ("./gradlew build", "gradlew"), ("/usr/bin/swift test", "swift"),
            ("npm test | tee log", "npm"), ("make&&./run", "make"), ("sleep 1;ls", "sleep"),
            ("CI=1 npm test", "npm"), (#"A= B="x y" C='&& z' D=a"b c"d make"#, "make"),
            ("cd app && ./gradlew build", "gradlew"), ("cd app; CI=1 make", "make"), ("cd a && cd b && make", "make"),
            ("sudo make install", "make"), ("time CI=1 make", "make"), ("sudo -u me make", "sudo"), ("sudo", "sudo"),
            ("timeout 9 make", "timeout"),
            ("cd app", "cd"), ("cd app || make", "cd"), ("cdrecord x && y", "cdrecord"),
            ("ビルド 全部", "ビルド"), ("ma\u{202E}ke", "make"), (#"B="cut off"#, #"B="cut"#), ("/", "/"), ("", ""),
        ] {
            XCTAssertEqual(end(typed).name, name, typed)
        }
    }

    func testOnlyALongCommandInATabNotLookedAtAndWithoutClaudeCodeIsNews() {
        let cases: [(ran: TimeInterval, claude: ClaudeStatus?, isLookedAt: Bool, news: Bool)] = [
            (10.001, nil, false, true), (10, nil, false, false), (0, nil, false, false), (3600, nil, false, true),
            (60, nil, true, false), (60, .idle, false, false), (60, .working, false, false),
        ]
        for (ran, claude, isLookedAt, news) in cases {
            XCTAssertEqual(end(ran: ran).isNews(claude: claude, isLookedAt: isLookedAt), news, "\(ran) \(String(describing: claude)) \(isLookedAt)")
        }
    }

    func testAFailureSaysItsExitCode() {
        for words in [end(code: 130).line, end(code: 130).notice] {
            XCTAssertTrue(words.contains("make") && words.contains("130"), words)
        }
        XCTAssertFalse(end(code: 0).line.contains("0)"), end(code: 0).line)
    }
}
