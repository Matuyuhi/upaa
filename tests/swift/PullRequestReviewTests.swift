import XCTest
@testable import UpaaKit

/// What the links panel makes of GitHub's answer about a pull request's reviews.
final class PullRequestReviewTests: XCTestCase {
    private func review(decision: String?, reviews: [Any] = [], asked: Int = 0) -> PullRequestReview? {
        PullRequestReview(["reviewDecision": decision as Any? ?? NSNull(), "latestOpinionatedReviews": ["nodes": reviews],
                           "reviewRequests": ["totalCount": asked]])
    }

    private let approved = ["state": "APPROVED"], changes = ["state": "CHANGES_REQUESTED"]

    func testGitHubsDecisionCountsWhereItMakesOne() {
        XCTAssertEqual(review(decision: "APPROVED"), .approved)
        XCTAssertEqual(review(decision: "CHANGES_REQUESTED"), .changesRequested)
        XCTAssertEqual(review(decision: "REVIEW_REQUIRED"), .waiting)
        XCTAssertEqual(review(decision: "REVIEW_REQUIRED", reviews: [approved]), .waiting, "one of the two it needs")
    }

    func testElsewhereTheReviewsDo() {
        XCTAssertEqual(review(decision: nil, reviews: [approved]), .approved)
        XCTAssertEqual(review(decision: nil, reviews: [approved, changes]), .changesRequested)
        XCTAssertEqual(review(decision: nil, reviews: [approved], asked: 1), .approved)
        XCTAssertEqual(review(decision: nil, asked: 1), .waiting)
    }

    func testNothingToTellWithoutAny() {
        XCTAssertNil(review(decision: nil))
        XCTAssertNil(review(decision: nil, reviews: [NSNull(), ["state": NSNull()]]))
        XCTAssertNil(PullRequestReview([:]))
    }
}
