import XCTest
@testable import UpaaKit

/// What the links panel makes of GitHub's list of a commit's checks.
final class PullRequestChecksTests: XCTestCase {
    /// A check run of GitHub Actions; no conclusion while it is not over.
    private func run(_ name: String, _ conclusion: String?, workflow: String = "test", started: String? = "2026-12-23T00:00:00Z",
                     page: String? = nil) -> [String: Any] {
        ["name": name, "conclusion": conclusion as Any? ?? NSNull(), "startedAt": started as Any? ?? NSNull(),
         "detailsUrl": page ?? "https://github.com/a/b/actions/runs/1/job/\(name)",
         "checkSuite": ["workflowRun": ["event": "pull_request", "workflow": ["name": workflow]] as [String: Any]]]
    }

    private func status(_ context: String, _ state: String, page: Any = NSNull()) -> [String: Any] {
        ["context": context, "state": state, "targetUrl": page]
    }

    private func checks(_ nodes: [Any], more: Bool = false) -> PullRequestChecks? {
        PullRequestChecks(["nodes": nodes, "pageInfo": ["hasNextPage": more]])
    }

    func testPassedOnceNothingIsLeftAndNothingFailed() {
        XCTAssertEqual(checks([run("a", "SUCCESS"), run("b", "SKIPPED"), run("c", "NEUTRAL"), status("d", "SUCCESS")]), .passed)
    }

    func testRunningCountsWhatIsOver() {
        XCTAssertEqual(checks([run("a", "SUCCESS"), run("b", nil), run("c", "SKIPPED"), status("d", "PENDING"), status("e", "EXPECTED")]),
                       .running(done: 2, all: 5))
        XCTAssertEqual(checks([run("a", nil, started: nil)]), .running(done: 0, all: 1))
    }

    func testAFailureShowsWhileOthersStillRun() {
        for conclusion in ["FAILURE", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED", "STARTUP_FAILURE", "STALE"] {
            XCTAssertEqual(checks([run("lint", "SUCCESS"), run("unit", conclusion), run("screens", nil)]),
                           .failed(names: ["unit"], page: "https://github.com/a/b/actions/runs/1/job/unit"), conclusion)
        }
        XCTAssertEqual(checks([status("ci/a", "ERROR", page: "https://ci.example.com/1"), status("ci/b", "FAILURE")]),
                       .failed(names: ["ci/a", "ci/b"], page: "https://ci.example.com/1"))
    }

    func testTheLastTryOfACheckCounts() {
        let first = run("unit", "FAILURE", started: "2026-12-23T00:00:00Z")
        let again = run("unit", "SUCCESS", started: "2026-12-23T00:10:00Z")
        XCTAssertEqual(checks([first, again]), .passed)
        XCTAssertEqual(checks([again, first]), .passed)
        // Not started yet.
        XCTAssertEqual(checks([run("unit", nil, started: nil), first]), .running(done: 0, all: 1))
        // The same name in another workflow is another check.
        XCTAssertEqual(checks([first, run("unit", "SUCCESS", workflow: "nightly", started: "2026-12-23T00:10:00Z")]),
                       .failed(names: ["unit"], page: "https://github.com/a/b/actions/runs/1/job/unit"))
    }

    func testOnlyAWebPageOpensForAFailedCheck() {
        for page in ["file:///Applications/Calculator.app", "javascript:alert(1)", "ssh://example.com", "/a/b", ""] {
            XCTAssertEqual(checks([run("unit", "FAILURE", page: page)]), .failed(names: ["unit"], page: nil), page)
        }
        XCTAssertEqual(checks([status("a", "FAILURE"), status("b", "FAILURE", page: "http://example.com/b")]),
                       .failed(names: ["a", "b"], page: "http://example.com/b"))
    }

    func testAListCutShortTellsOnlyOfAFailure() {
        XCTAssertNil(checks([run("a", "SUCCESS")], more: true))
        XCTAssertNil(checks([run("a", "SUCCESS"), run("b", nil)], more: true))
        XCTAssertEqual(checks([run("a", "SUCCESS"), status("b", "FAILURE")], more: true), .failed(names: ["b"], page: nil))
    }

    func testNothingToTellWithoutChecks() {
        XCTAssertNil(checks([]))
        XCTAssertNil(checks([NSNull(), "text", ["name": NSNull()], [:] as [String: Any]]))
        XCTAssertNil(PullRequestChecks([:]))
    }
}
