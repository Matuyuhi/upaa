import XCTest
@testable import UpaaKit

/// A temporary folder for one test's git repositories, with a config that stands for the user's.
final class GitFolder {
    let url: URL
    private static let variables = ["GIT_CONFIG_GLOBAL", "GIT_CONFIG_NOSYSTEM"]

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try write("[user]\n\tname = test\n\temail = test@localhost\n", to: "user")
        setenv(Self.variables[0], path("user"), 1)
        setenv(Self.variables[1], "1", 1)
    }

    func remove() throws {
        Self.variables.forEach { unsetenv($0) }
        try FileManager.default.removeItem(at: url)
    }

    /// The path of name in the folder, or, with "", the folder's own, without a / at its end.
    func path(_ name: String) -> String {
        name.isEmpty ? url.path : url.appendingPathComponent(name).path
    }

    /// git as typed in a shell.
    func git(_ arguments: String..., in repository: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", path(repository)] + arguments
        _ = try process.output()
        XCTAssertEqual(process.terminationStatus, 0, arguments.joined(separator: " "))
    }

    func write(_ text: String, to name: String) throws {
        try text.write(toFile: path(name), atomically: true, encoding: .utf8)
    }

    /// A repository with a file note.txt committed.
    func repository(_ name: String, _ text: String = "before\n") throws {
        try FileManager.default.createDirectory(atPath: path(name), withIntermediateDirectories: true)
        try git("init", "-q", "-b", "main", in: name)
        try write(text, to: name + "/note.txt")
        try git("add", ".", in: name)
        try git("commit", "-qm", "first", in: name)
    }
}
