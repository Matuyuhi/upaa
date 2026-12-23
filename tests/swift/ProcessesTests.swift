import XCTest
@testable import UpaaKit

final class ProcessesTests: XCTestCase {
    private func started(_ count: Int32, _ rest: String) -> ArraySlice<UInt8> {
        (withUnsafeBytes(of: count) { Array($0) } + Array(rest.utf8))[...]
    }

    func testTheArgumentsEndBeforeTheEnvironment() {
        for (bytes, arguments) in [
            (started(3, "/usr/bin/git\0\0\0\0git\0fetch\0\0SECRET=1\0"), ["git", "fetch", ""]),
            (started(1, "/usr/bin/ssh\0ssh\0SECRET=1\0"), ["ssh"]),
            // Cut off, broken or empty.
            (started(3, "/usr/bin/git\0git\0fe"), ["git", "fe"]),
            (started(2, "/usr/bin/git"), []),
            (started(0, "/usr/bin/git\0git\0"), []),
            (started(-1, "/usr/bin/git\0git\0"), []),
            ([1, 0], []),
            ([], []),
        ] as [(ArraySlice<UInt8>, [String])] {
            XCTAssertEqual(Processes.arguments(in: bytes), arguments)
        }
    }

    func testAProcessIsReadFromTheKernel() throws {
        let sleep = Process()
        sleep.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleep.arguments = ["60"]
        try sleep.run()
        defer {
            sleep.terminate()
            sleep.waitUntilExit()
        }
        XCTAssertEqual(Processes.path(of: sleep.processIdentifier), "/bin/sleep")
        XCTAssertEqual(Processes.arguments(of: sleep.processIdentifier), ["/bin/sleep", "60"])
        XCTAssertEqual(Processes.line(from: sleep.processIdentifier).prefix(2), [sleep.processIdentifier, getpid()])
    }
}
