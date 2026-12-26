import XCTest
@testable import UpaaKit

/// When the links panel asks GitHub about its pull requests, and what it keeps of the answers.
final class PullRequestReadsTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private var reads = PullRequestReads()

    private func pullRequests(_ numbers: ClosedRange<Int>) -> [PullRequest] {
        numbers.map { PullRequest("https://github.com/a/b/pull/\($0)")! }
    }

    /// GitHub's answer about as many pull requests as it has stages, each titled by its place; nil for one it does not
    /// have.
    private func answer(_ stages: [String?], remaining: Int = 5000, reset: String = "2001-01-01T01:00:00Z") -> String {
        let each = stages.enumerated().map { index, stage in
            #""p\#(index)":"# + (stage.map { #"{"pullRequest":{"title":"\#(index)","state":"\#($0)"}}"# } ?? "null")
        }
        return #"{"data":{"rateLimit":{"limit":5000,"remaining":\#(remaining),"resetAt":"\#(reset)"},\#(each.joined(separator: ","))}}"#
    }

    /// Asks as the panel does, and takes the answer; false when nothing was due.
    private func read(_ shown: [PullRequest], at time: TimeInterval, _ answer: String?) -> Bool {
        let asked = reads.due(shown, now: start + time)
        if !asked.isEmpty { reads.take(answer, to: asked, now: start + time) }
        return !asked.isEmpty
    }

    private func titles(_ shown: [PullRequest], at time: TimeInterval) -> [String?] {
        shown.map { reads.state(of: $0, now: start + time)?.title }
    }

    func testAllAreReadTogetherEvery30SecondsAndANewOneAtOnce() {
        let two = pullRequests(1...2), three = pullRequests(1...3)
        XCTAssertTrue(read(two, at: 0, answer(["OPEN", "OPEN"])))
        XCTAssertEqual(titles(two, at: 0), ["0", "1"])
        XCTAssertEqual(reads.due(two, now: start + 29), [])
        XCTAssertEqual(reads.due(three, now: start + 3), three)
        XCTAssertEqual(reads.due(two, now: start + 30), two)
        XCTAssertEqual(reads.due([], now: start + 30), [])
    }

    func testAMergedOneIsNotReadAgainAndKeepsShowing() {
        let shown = pullRequests(1...3)
        XCTAssertTrue(read(shown, at: 0, answer(["MERGED", "OPEN", "CLOSED"])))
        XCTAssertEqual(reads.due(shown, now: start + 30), Array(shown[1...]))
        XCTAssertEqual(titles(shown, at: 86400), ["0", nil, nil])
    }

    func testTheNewest20AreReadAndTheNextOnceSomeAreMerged() {
        let shown = pullRequests(1...25)
        XCTAssertEqual(reads.due(shown, now: start), Array(shown[..<20]))
        XCTAssertTrue(read(shown, at: 0, answer(Array(repeating: "OPEN", count: 20))))
        XCTAssertEqual(reads.due(shown, now: start + 3), [], "the ones past them do not count as new")
        XCTAssertTrue(read(shown, at: 30, answer(["MERGED"] + Array(repeating: "OPEN", count: 19))))
        XCTAssertEqual(reads.due(shown, now: start + 33), Array(shown[1..<21]))
    }

    func testOneTheLoginCannotSeeShowsNothingAndTheOthersDo() {
        let shown = pullRequests(1...3)
        XCTAssertTrue(read(shown, at: 0, answer(["OPEN", nil, "OPEN"])))
        XCTAssertEqual(titles(shown, at: 0), ["0", nil, "2"])
        XCTAssertEqual(reads.due(shown, now: start + 3), [])
    }

    func testAfterAReadThatFailedItWaits() {
        let shown = pullRequests(1...1), whole = answer(["OPEN"])
        // gh is missing or not signed in, no login, over the limit, cut off, and not JSON.
        for failed in [nil, "", #"{"message":"Bad credentials"}"#, #"{"data":null,"errors":[{"type":"RATE_LIMITED"}]}"#,
                       String(whole.dropLast(5)), "[]", "gh: error"] {
            reads = PullRequestReads()
            XCTAssertTrue(read(shown, at: 0, whole))
            XCTAssertTrue(read(shown, at: 30, failed))
            XCTAssertEqual(titles(shown, at: 30), ["0"], "one failed read does not clear the row: \(failed ?? "nil")")
            XCTAssertEqual(reads.due(shown, now: start + 149), [])
            XCTAssertEqual(reads.due(shown, now: start + 150), shown)
        }
    }

    func testWhatWasReadLongAgoDoesNotShow() {
        let shown = pullRequests(1...1)
        XCTAssertTrue(read(shown, at: 0, answer(["OPEN"])))
        XCTAssertEqual(titles(shown, at: 299), ["0"])
        XCTAssertEqual(titles(shown, at: 300), [nil])
    }

    func testTheLastFifthOfTheHourlyLimitIsLeftToOthers() {
        let shown = pullRequests(1...1)
        XCTAssertTrue(read(shown, at: 0, answer(["OPEN"], remaining: 1000)))
        XCTAssertTrue(read(shown, at: 30, answer(["OPEN"], remaining: 999)))
        XCTAssertEqual(titles(shown, at: 30), ["0"])
        // The reset is an hour after the start.
        XCTAssertEqual(reads.due(shown, now: start + 3599), [])
        XCTAssertEqual(reads.due(shown, now: start + 3600), shown)
        // With no time to go by, as after a failed read.
        reads = PullRequestReads()
        XCTAssertTrue(read(shown, at: 0, answer(["OPEN"], remaining: 0, reset: "soon")))
        XCTAssertEqual(reads.due(shown, now: start + 119), [])
        XCTAssertEqual(reads.due(shown, now: start + 120), shown)
    }
}
