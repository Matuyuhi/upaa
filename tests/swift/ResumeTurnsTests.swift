import XCTest
@testable import UpaaKit

/// The turns in which the Claude Codes from last time start (#382, #436).
@MainActor
final class ResumeTurnsTests: XCTestCase {
    private let gap: TimeInterval = 0.05
    /// How long the last of them may take on a busy machine.
    private let limit: TimeInterval = 5
    private var turns: ResumeTurns!
    private var waiting: [String] = []
    private var started: [(name: String, at: Date)] = []
    private var allStarted: XCTestExpectation!

    private func wait(_ names: [String]) {
        waiting = names
        allStarted = expectation(description: "all started")
        turns = ResumeTurns(gap: gap) { [unowned self] in
            if let next = self.waiting.first { self.start(next) }
        }
    }

    private func start(_ name: String) {
        waiting.removeAll { $0 == name }
        started.append((name, Date()))
        turns.started()
        if waiting.isEmpty { allStarted.fulfill() }
    }

    /// A timer may fire a little early by the clock that Date reads.
    private func assertApart(_ first: Int, _ second: Int, line: UInt = #line) {
        XCTAssertGreaterThan(started[second].at.timeIntervalSince(started[first].at), gap * 0.9, line: line)
    }

    func testTheyStartOneAtATime() {
        wait(["a", "b", "c"])
        turns.begin()
        XCTAssertEqual(started.map(\.name), ["a"], "the first at once")
        turns.begin()
        XCTAssertEqual(started.map(\.name), ["a"], "more tabs opened meanwhile do not start another")
        wait(for: [allStarted], timeout: limit)
        XCTAssertEqual(started.map(\.name), ["a", "b", "c"])
        assertApart(0, 1)
        assertApart(1, 2)
    }

    func testOnePickedBeforeItsTurnPutsTheNextOneOff() {
        wait(["a", "b", "c"])
        turns.begin()
        start("c")
        wait(for: [allStarted], timeout: limit)
        XCTAssertEqual(started.map(\.name), ["a", "c", "b"])
        assertApart(1, 2)
    }
}
