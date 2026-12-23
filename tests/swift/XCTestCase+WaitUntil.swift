import XCTest

extension XCTestCase {
    /// Runs the main queue until isTrue is, and fails the test if it does not become so within limit seconds, which are enough
    /// for a program to start on a busy machine. what names it in the failure.
    @MainActor
    func wait(for what: String, limit: TimeInterval = 20, until isTrue: () -> Bool) {
        let end = Date(timeIntervalSinceNow: limit)
        while !isTrue() {
            guard Date() < end else { return XCTFail("no \(what)") }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }
}
