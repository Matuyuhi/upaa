import XCTest
@testable import UpaaKit

/// The limits the usage panel takes from what each tool answers.
final class UsageLimitsTests: XCTestCase {
    /// Each limit's name, the percent used and when it resets, or nil for an answer without limits.
    private func limits(_ read: (Any?) -> [Usage.Limit]?, _ answer: String) -> [String]? {
        read(Usage.json(answer))?.map { limit in
            "\(limit.name) \(limit.usedPercent) \(limit.resets.map { $0.ISO8601Format() } ?? "-")"
        }
    }

    func testClaudesLimitsAreTheSessionTheWeekAndTheWeekOfAModel() {
        XCTAssertEqual(limits(Usage.claudeLimits, """
            {"limits": [
              {"kind": "session", "percent": 42, "resets_at": "2027-01-05T03:00:00.123456+00:00"},
              {"kind": "weekly_all", "percent": 7.5, "resets_at": "2027-01-08T00:00:00Z"},
              {"kind": "weekly_scoped", "percent": 100, "resets_at": null, "scope": {"model": {"display_name": "Large"}}},
              {"kind": "weekly_scoped", "percent": 0},
              {"kind": "one added later", "percent": 1},
              {"kind": "session"}
            ]}
            """), ["5h 42.0 2027-01-05T03:00:00Z", "Week 7.5 2027-01-08T00:00:00Z", "Week (Large) 100.0 -", "Week (?) 0.0 -"])
        XCTAssertEqual(limits(Usage.claudeLimits, #"{"limits": []}"#), [])
    }

    /// Codex says how much of the month is left, and how much of the other windows is used.
    func testCodexsLimitsAreAMonthsOrThoseOfTwoWindows() {
        XCTAssertEqual(limits(Usage.codexLimits, """
            {"id": 2, "result": {"rateLimits": {"individualLimit": {"remainingPercent": 90, "resetsAt": 1798761600}}}}
            """), ["Month 10.0 2027-01-01T00:00:00Z"])
        XCTAssertEqual(limits(Usage.codexLimits, """
            {"id": 2, "result": {"rateLimits": {
              "primary": {"usedPercent": 25, "windowDurationMins": 300, "resetsAt": 1798761600},
              "secondary": {"usedPercent": 60, "windowDurationMins": 10080}, "individualLimit": null
            }}}
            """), ["5h 25.0 2027-01-01T00:00:00Z", "Week 60.0 -"])
        // One minute short of a week, and a plan whose only window is a week's.
        for (minutes, name) in [(10079, "5h"), (10080, "Week")] {
            XCTAssertEqual(limits(Usage.codexLimits, """
                {"result": {"rateLimits": {"primary": {"usedPercent": 1, "windowDurationMins": \(minutes)}}}}
                """), ["\(name) 1.0 -"])
        }
    }

    func testCopilotsLimitIsWhatIsUsedOfThePremiumRequests() {
        XCTAssertEqual(limits(Usage.copilotLimits, """
            {"quota_reset_date": "2027-01-01",
             "quota_snapshots": {"premium_interactions": {"unlimited": false, "percent_remaining": 87.5}}}
            """), ["Premium 12.5 2027-01-01T00:00:00Z"])
        XCTAssertEqual(limits(Usage.copilotLimits, """
            {"quota_snapshots": {"premium_interactions": {"unlimited": true, "percent_remaining": 100}}}
            """), [])
    }

    /// The panel then says why it has none, in place of an empty list.
    func testAnAnswerOfAnotherShapeHasNoLimits() {
        for answer in ["", "null", "[]", "{}", #"{"limits": {}, "result": {}, "quota_snapshots": {}}"#, #"{"limits": [{"kind""#] {
            XCTAssertNil(limits(Usage.claudeLimits, answer), answer)
            XCTAssertNil(limits(Usage.codexLimits, answer), answer)
            XCTAssertNil(limits(Usage.copilotLimits, answer), answer)
        }
    }
}
