import XCTest
@testable import UpaaKit

/// How often each destination is told of (#806).
final class WarnedHostsTests: XCTestCase {
    private let domain = "upaa.tests.warned-hosts"

    func testEachDestinationIsToldOfOnceADay() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        let calendar = Calendar.current
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9)))
        let midnight = calendar.startOfDay(for: try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: morning)))

        let warned = WarnedHosts(in: defaults)
        XCTAssertFalse(warned.contains("me@prod:22", now: morning))
        warned.add("me@prod:22", now: morning)
        XCTAssertTrue(warned.contains("me@prod:22", now: midnight.addingTimeInterval(-1)))
        XCTAssertFalse(warned.contains("me@prod:2222", now: morning))
        XCTAssertFalse(warned.contains("me@prod:22", now: midnight))
        // And is not kept longer.
        warned.add("me@other:22", now: midnight)
        XCTAssertFalse(warned.contains("me@prod:22", now: morning))
    }
}
