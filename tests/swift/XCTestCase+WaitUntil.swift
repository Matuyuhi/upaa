import XCTest

extension XCTestCase {
    /// How long what a test waits for may take on a busy machine.
    private static let limit: TimeInterval = 20

    /// Runs the main queue until isTrue is, and fails the test if it does not become so. what names it in the failure.
    @MainActor
    func wait(for what: String, until isTrue: () -> Bool) {
        let end = Date(timeIntervalSinceNow: Self.limit)
        while !isTrue() {
            guard Date() < end else { return XCTFail("no \(what)") }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }
}
