import XCTest
@testable import UpaaKit

final class PaneWaitTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    /// What each look gives, at the given seconds.
    private func looks(_ steps: [(seconds: TimeInterval, claude: ClaudeStatus?, atPrompt: Bool)],
                       command: CommandEnd? = nil) -> [String?] {
        let wait = PaneWait()
        return steps.map {
            wait.look(claude: $0.claude, atPrompt: $0.atPrompt, command: command, now: start.addingTimeInterval($0.seconds))
        }
    }

    private func end(code: Int) -> CommandEnd { CommandEnd(typed: "make", code: code, ran: 1) }

    func testAShellIsDoneOnceItStaysAtItsPrompt() {
        let settles = PaneWait.promptSettles
        XCTAssertEqual(looks([(0, nil, false), (1, nil, true), (1 + settles / 2, nil, true), (1 + settles, nil, true)]),
                       [nil, nil, nil, "done"])
    }

    func testACommandsResultTakesThePlaceOfDoneButNotOfClaudeCodesState() {
        let settles = PaneWait.claudeSettles
        for (code, claude, word) in [(0, nil, "succeeded"), (1, nil, "failed 1"), (130, nil, "failed 130"), (1, .idle, "idle")]
            as [(Int, ClaudeStatus?, String)] {
            XCTAssertEqual(looks([(0, claude, true), (settles, claude, true)], command: end(code: code)), [nil, word])
        }
    }

    /// The prompt may show before the report of the command's end has reached the main thread.
    func testAResultThatComesAfterThePromptIsWaitedFor() {
        let settles = PaneWait.promptSettles
        let wait = PaneWait()
        let steps: [(seconds: TimeInterval, command: CommandEnd?)] = [
            (0, nil), (settles / 2, end(code: 2)), (settles, end(code: 2)), (settles * 1.5, end(code: 2)),
        ]
        let words = steps.map {
            wait.look(claude: nil, atPrompt: true, command: $0.command, now: start.addingTimeInterval($0.seconds))
        }
        XCTAssertEqual(words, [nil, nil, nil, "failed 2"])
    }

    /// The prompt shows for a moment before the shell reads the command typed ahead of it.
    func testAPromptBeforeTheCommandStartsIsNotTheEnd() {
        let settles = PaneWait.promptSettles
        XCTAssertEqual(looks([(0, nil, true), (settles / 2, nil, false), (settles, nil, false), (2 * settles, nil, true),
                              (3 * settles, nil, true)]),
                       [nil, nil, nil, nil, "done"])
    }

    func testClaudeCodeEndsWithItsTurnOrAQuestion() {
        let settles = PaneWait.claudeSettles
        for (status, word) in [(ClaudeStatus.idle, "idle"), (.asking, "asking")] {
            XCTAssertEqual(looks([(0, .working, false), (1, status, false), (1 + settles / 2, status, false),
                                  (1 + settles, status, false)]),
                           [nil, nil, nil, word])
        }
    }

    /// Its status is still the last turn's for a moment after a message is sent.
    func testAMessageJustSentIsWaitedFor() {
        let settles = PaneWait.claudeSettles
        XCTAssertEqual(looks([(0, .idle, false), (settles / 2, .working, false), (settles, .working, false)]),
                       [nil, nil, nil])
    }

    /// A question after a turn counts from when it came.
    func testAChangeOfHowItEndedStartsAgain() {
        let settles = PaneWait.claudeSettles
        XCTAssertEqual(looks([(0, .idle, false), (settles / 2, .asking, false), (settles, .asking, false),
                              (settles * 1.5, .asking, false)]),
                       [nil, nil, nil, "asking"])
    }
}
