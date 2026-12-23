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

    private func sleep(from input: Any?, to output: Any?) throws -> Process {
        let sleep = Process()
        sleep.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleep.arguments = ["60"]
        sleep.standardInput = input
        sleep.standardOutput = output
        try sleep.run()
        addTeardownBlock {
            sleep.terminate()
            sleep.waitUntilExit()
        }
        return sleep
    }

    func testAllThatCanReadAProcesssOutputAreFound() throws {
        let pipe = Pipe()
        let writer = try sleep(from: FileHandle.nullDevice, to: pipe)
        XCTAssertEqual(Processes.readers(ofOutputOf: writer.processIdentifier), [getpid()])
        XCTAssertTrue(SSHAsker.isHeard(writer.processIdentifier, onlyBy: getpid()))
        let other = try sleep(from: pipe.fileHandleForReading, to: FileHandle.nullDevice)
        XCTAssertEqual(Processes.readers(ofOutputOf: writer.processIdentifier), [getpid(), other.processIdentifier])
        XCTAssertFalse(SSHAsker.isHeard(writer.processIdentifier, onlyBy: getpid()))
        XCTAssertNil(Processes.readers(ofOutputOf: other.processIdentifier), "no pipe")
    }

    /// A name is kept in the defaults, and its number is another process's later.
    func testAProcessRunsUntilItEnds() throws {
        let sleep = try sleep(from: nil, to: nil)
        let name = try XCTUnwrap(Processes.name(of: sleep.processIdentifier))
        XCTAssertTrue(Processes.runs(name))
        for other in ["\(sleep.processIdentifier) 1.1", "\(sleep.processIdentifier)", "quit \(name)", "-1 1.1", ""] {
            XCTAssertFalse(Processes.runs(other), other)
        }
        sleep.terminate()
        sleep.waitUntilExit()
        XCTAssertFalse(Processes.runs(name))
    }

    func testAProcessIsReadFromTheKernel() throws {
        let sleep = try sleep(from: nil, to: nil)
        XCTAssertEqual(Processes.path(of: sleep.processIdentifier), "/bin/sleep")
        XCTAssertEqual(Processes.arguments(of: sleep.processIdentifier), ["/bin/sleep", "60"])
        XCTAssertEqual(Processes.line(from: sleep.processIdentifier).prefix(2), [sleep.processIdentifier, getpid()])
    }
}
