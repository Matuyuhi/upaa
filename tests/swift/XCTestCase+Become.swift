import XCTest

extension XCTestCase {
    /// Waits up to 10 seconds until the value is the expected one, and fails when it is not by then.
    @MainActor
    func expect<Value: Equatable>(_ value: @autoclosure () -> Value, toBecome expected: Value, file: StaticString = #filePath,
                                  line: UInt = #line) async throws {
        for _ in 0..<1000 {
            if value() == expected { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(value(), expected, file: file, line: line)
    }
}
