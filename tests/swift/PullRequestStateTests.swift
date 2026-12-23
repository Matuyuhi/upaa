import XCTest
@testable import UpaaKit

/// What the links panel makes of GitHub's answer about one pull request.
final class PullRequestStateTests: XCTestCase {
    /// An open pull request whose only check failed and which waits for a review, with fields put over it.
    private func state(_ fields: [String: Any] = [:]) -> PullRequestState? {
        let checks: [String: Any] = ["contexts": ["nodes": [["context": "ci", "state": "FAILURE"]]]]
        let open: [String: Any] = [
            "title": "A title", "state": "OPEN", "isDraft": false, "reviewDecision": "REVIEW_REQUIRED",
            "commits": ["nodes": [["commit": ["statusCheckRollup": checks]]]],
        ]
        return PullRequestState(open.merging(fields) { $1 })
    }

    func testAnOpenOneHasItsChecksAndReviews() {
        XCTAssertEqual(state()?.title, "A title")
        XCTAssertEqual(state()?.stage, .open)
        XCTAssertEqual(state()?.checks, .failed(names: ["ci"], page: nil))
        XCTAssertEqual(state()?.review, .waiting)
        XCTAssertEqual(state()?.isDraft, false)
    }

    func testADraftHasItsChecksAndWaitsForNoReview() {
        let draft = state(["isDraft": true])
        XCTAssertEqual(draft?.isDraft, true)
        XCTAssertEqual(draft?.checks, .failed(names: ["ci"], page: nil))
        XCTAssertNil(draft?.review)
    }

    func testOnceItIsOverItsChecksAndReviewsNoLongerMatter() {
        for (name, stage) in [("MERGED", PullRequestStage.merged), ("CLOSED", .closed)] {
            let over = state(["state": name, "isDraft": true])
            XCTAssertEqual(over?.stage, stage)
            XCTAssertNil(over?.checks)
            XCTAssertNil(over?.review)
            XCTAssertEqual(over?.isDraft, false)
        }
    }

    func testWithoutCITheRestStillShows() {
        for commits in [NSNull(), ["nodes": [Any]()], ["nodes": [["commit": ["statusCheckRollup": NSNull()]]]]] as [Any] {
            XCTAssertEqual(state(["commits": commits])?.title, "A title")
            XCTAssertNil(state(["commits": commits])?.checks)
        }
    }

    func testOthersWordsStayOnOneLineInTheirDirection() {
        let written = "a\u{1b}[31m\u{7}b\nc\u{202e}d\u{2066}e\u{2028}f 日本語 👩‍👩‍👧"
        XCTAssertEqual(state(["title": written])?.title, "a[31mbcdef 日本語 👩‍👩‍👧")
        let checks: [String: Any] = ["contexts": ["nodes": [["context": "c\u{202e}\ni", "state": "FAILURE"]]]]
        XCTAssertEqual(state(["commits": ["nodes": [["commit": ["statusCheckRollup": checks]]]]])?.checks, .failed(names: ["ci"], page: nil))
    }

    func testAnAnswerThatIsNotAPullRequestIsNone() {
        for fields: [String: Any] in [["title": NSNull()], ["title": 1], ["state": NSNull()], ["state": "NEW"]] {
            XCTAssertNil(state(fields), "\(fields)")
        }
        XCTAssertNil(PullRequestState([:]))
    }
}
