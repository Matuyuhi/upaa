import IOKit.pwr_mgt
import XCTest
@testable import UpaaKit

/// Asks macOS itself what this process holds, as pmset -g assertions does.
final class KeepAwakeTests: XCTestCase {
    private let awake = KeepAwake()

    override func tearDown() {
        awake.follow([])
    }

    /// The kinds of sleep this process holds off.
    private func held() throws -> [String] {
        var all: Unmanaged<CFDictionary>?
        XCTAssertEqual(IOPMCopyAssertionsByProcess(&all), kIOReturnSuccess)
        let assertions = try XCTUnwrap(all?.takeRetainedValue() as? [NSNumber: [[String: Any]]])
        return (assertions[NSNumber(value: getpid())] ?? []).compactMap { $0[kIOPMAssertionTypeKey] as? String }
    }

    func testOnlyWorkHoldsTheMacAwakeAndNotTheDisplay() throws {
        XCTAssertEqual(try held(), [])
        awake.follow([.working])
        XCTAssertEqual(try held(), [kIOPMAssertPreventUserIdleSystemSleep])
        awake.follow([.working, .working])
        XCTAssertEqual(try held(), [kIOPMAssertPreventUserIdleSystemSleep], "held once, however many work")
    }

    func testItSleepsAgainOnceNoneWorks() throws {
        // Waits for an answer, its turn over, and none left: the tab closed or the setting turned off.
        for after in [[.asking], [.idle], [.asking, .idle], []] as [[ClaudeStatus]] {
            awake.follow([.working])
            XCTAssertEqual(try held().count, 1)
            awake.follow(after)
            XCTAssertEqual(try held(), [], "\(after)")
        }
    }

    func testOneThatWorksBesideOneThatAsksHoldsIt() throws {
        awake.follow([.asking, .working])
        XCTAssertEqual(try held().count, 1)
    }
}
