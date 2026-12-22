import AppKit
import XCTest
@testable import UpaaKit

/// What the Changes panel reads with git.
@MainActor
final class ChangesPanelTests: XCTestCase {
    private var folder: URL!
    private let variables = ["GIT_CONFIG_GLOBAL", "GIT_CONFIG_NOSYSTEM"]

    /// Each test has a folder of its own, with a config that stands for the user's.
    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "[user]\n\tname = test\n\temail = test@localhost\n".write(to: folder.appendingPathComponent("user"), atomically: true, encoding: .utf8)
        setenv(variables[0], folder.appendingPathComponent("user").path, 1)
        setenv(variables[1], "1", 1)
    }

    override func tearDown() async throws {
        variables.forEach { unsetenv($0) }
        try FileManager.default.removeItem(at: folder)
    }

    /// git as typed in a shell.
    private func git(_ arguments: String..., in repository: String) throws {
        let process = try Process.run(URL(fileURLWithPath: "/usr/bin/git"),
                                      arguments: ["-C", folder.appendingPathComponent(repository).path] + arguments)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, arguments.joined(separator: " "))
    }

    private func write(_ text: String, to path: String) throws {
        try text.write(to: folder.appendingPathComponent(path), atomically: true, encoding: .utf8)
    }

    /// A repository with a file note.txt committed.
    private func repository(_ name: String, _ text: String = "before\n") throws {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        try git("init", "-q", "-b", "main", in: name)
        try write(text, to: name + "/note.txt")
        try git("add", ".", in: name)
        try git("commit", "-qm", "first", in: name)
    }

    /// The words the panel shows once it has read the repository.
    private func shown(_ repository: String) async -> [String] {
        let panel = ChangesPanel(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        await withCheckedContinuation { (read: CheckedContinuation<Void, Never>) in
            panel.onUpdate = { _ in
                panel.onUpdate = nil
                // The rows are made after this.
                DispatchQueue.main.async { read.resume() }
            }
            panel.refresh(directory: folder.appendingPathComponent(repository).path)
        }
        var views: [NSView] = [panel], words: [String] = []
        while let view = views.popLast() {
            if let field = view as? NSTextField { words.append(field.stringValue) }
            views += view.subviews
        }
        return words
    }

    func testReadsWithoutTheProgramsARepositoryNames() async throws {
        try repository("repo")
        try write("* filter=mark diff=mark\n", to: "repo/.git/info/attributes")
        // Each leaves its name in ran.
        let ran = folder.appendingPathComponent("ran")
        for (key, then) in [("core.fsmonitor", "false"), ("filter.mark.clean", "cat"), ("diff.mark.textconv", "cat <"),
                            ("diff.mark.command", "true")] {
            try git("config", key, "echo \(key) >> '\(ran.path)'; \(then)", in: "repo")
        }
        try write("after\n", to: "repo/note.txt")
        try git("status", "-s", in: "repo")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ran.path), "git by itself runs them")
        try FileManager.default.removeItem(at: ran)

        let words = await shown("repo")
        XCTAssertFalse(FileManager.default.fileExists(atPath: ran.path))
        XCTAssertTrue(words.contains("note.txt"), "\(words)")
        XCTAssertTrue(words.contains("before") && words.contains("after"), "\(words)")
    }

    func testReadsWithTheUsersOwnFilter() async throws {
        // The repository holds the text in capitals, which this filter writes, and the folder in small letters.
        try git("config", "--global", "filter.capitals.clean", "tr a-z A-Z", in: "")
        try repository("repo", "SAME\n")
        try write("* filter=capitals\n", to: "repo/.git/info/attributes")
        try write("same\n", to: "repo/note.txt")
        var words = await shown("repo")
        XCTAssertFalse(words.contains("note.txt"), "\(words)")

        // Also when the repository names another one in its place.
        try git("config", "filter.capitals.clean", "cat", in: "repo")
        words = await shown("repo")
        XCTAssertFalse(words.contains("note.txt"), "\(words)")
    }

    /// A repository with another one as its submodule sub.
    private func repositoryWithASubmodule() throws {
        try repository("library")
        try repository("repo")
        try git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", folder.appendingPathComponent("library").path, "sub",
                in: "repo")
        try git("commit", "-qm", "second", in: "repo")
    }

    func testListsASubmoduleWithChangedFiles() async throws {
        try repositoryWithASubmodule()
        var words = await shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")

        try write("after\n", to: "repo/sub/note.txt")
        words = await shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")

        try git("config", "--file", ".gitmodules", "submodule.sub.ignore", "dirty", in: "repo")
        words = await shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")
    }

    func testListsASubmoduleAtAnotherCommitUnlessAllIsIgnored() async throws {
        try repositoryWithASubmodule()
        try git("commit", "-q", "--allow-empty", "-m", "another", in: "repo/sub")
        var words = await shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")

        // What the config says goes over .gitmodules.
        try git("config", "--file", ".gitmodules", "submodule.sub.ignore", "none", in: "repo")
        try git("config", "submodule.sub.ignore", "all", in: "repo")
        words = await shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")

        try git("add", "sub", in: "repo")
        words = await shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")
    }
}
