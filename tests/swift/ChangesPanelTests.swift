import AppKit
import XCTest
@testable import UpaaKit

/// What the Changes panel reads with git.
@MainActor
final class ChangesPanelTests: XCTestCase {
    private var folder: GitFolder!

    override func setUp() async throws { folder = try GitFolder() }

    override func tearDown() async throws { try folder.remove() }

    /// The panel once it has read the repository.
    private func panel(_ repository: String) async -> ChangesPanel {
        let panel = ChangesPanel(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        await withCheckedContinuation { (read: CheckedContinuation<Void, Never>) in
            panel.onUpdate = { _ in
                panel.onUpdate = nil
                // The rows are made after this.
                DispatchQueue.main.async { read.resume() }
            }
            panel.refresh(directory: folder.path(repository))
        }
        return panel
    }

    /// The words the panel shows then.
    private func shown(_ repository: String) async -> [String] {
        var views: [NSView] = [await panel(repository)], words: [String] = []
        while let view = views.popLast() {
            if let field = view as? NSTextField { words.append(field.stringValue) }
            views += view.subviews
        }
        return words
    }

    /// The window's appearance goes by its background, whatever the Mac's is, and changes while the panel is open (#517).
    func testTheDiffsBoxFollowsLightAndDarkMode() async throws {
        try folder.repository("repo")
        try folder.write("after\n", to: "repo/note.txt")
        let panel = await self.panel("repo")
        let box = try XCTUnwrap(panel.diffRows?.superview as? Fill)
        for mode in [NSAppearance.Name.darkAqua, .aqua] {
            panel.appearance = NSAppearance(named: mode)
            box.effectiveAppearance.performAsCurrentDrawingAppearance {
                XCTAssertEqual(box.color.configValue, NSColor.textBackgroundColor.configValue, mode.rawValue)
            }
        }
    }

    func testReadsWithoutTheProgramsARepositoryNames() async throws {
        try folder.repository("repo")
        try folder.write("* filter=mark diff=mark\n", to: "repo/.git/info/attributes")
        // Each leaves its name in ran.
        let ran = folder.path("ran")
        for (key, then) in [("core.fsmonitor", "false"), ("filter.mark.clean", "cat"), ("diff.mark.textconv", "cat <"),
                            ("diff.mark.command", "true")] {
            try folder.git("config", key, "echo \(key) >> '\(ran)'; \(then)", in: "repo")
        }
        try folder.write("after\n", to: "repo/note.txt")
        try folder.git("status", "-s", in: "repo")
        XCTAssertTrue(FileManager.default.fileExists(atPath: ran), "git by itself runs them")
        try FileManager.default.removeItem(atPath: ran)

        let words = await shown("repo")
        XCTAssertFalse(FileManager.default.fileExists(atPath: ran))
        XCTAssertTrue(words.contains("note.txt"), "\(words)")
        XCTAssertTrue(words.contains("before") && words.contains("after"), "\(words)")
    }

    func testReadsWithTheUsersOwnFilter() async throws {
        // The repository holds the text in capitals, which this filter writes, and the folder in small letters.
        try folder.git("config", "--global", "filter.capitals.clean", "tr a-z A-Z", in: "")
        try folder.repository("repo", "SAME\n")
        try folder.write("* filter=capitals\n", to: "repo/.git/info/attributes")
        try folder.write("same\n", to: "repo/note.txt")
        var words = await shown("repo")
        XCTAssertFalse(words.contains("note.txt"), "\(words)")

        // Also when the repository names another one in its place.
        try folder.git("config", "filter.capitals.clean", "cat", in: "repo")
        words = await shown("repo")
        XCTAssertFalse(words.contains("note.txt"), "\(words)")
    }

    /// A repository with another one as its submodule sub.
    private func repositoryWithASubmodule() throws {
        try folder.repository("library")
        try folder.repository("repo")
        try folder.git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", folder.path("library"), "sub",
                in: "repo")
        try folder.git("commit", "-qm", "second", in: "repo")
    }

    func testListsASubmoduleWithChangedFiles() async throws {
        try repositoryWithASubmodule()
        var words = await shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")

        try folder.write("after\n", to: "repo/sub/note.txt")
        words = await shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")

        try folder.git("config", "--file", ".gitmodules", "submodule.sub.ignore", "dirty", in: "repo")
        words = await shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")
    }

    func testListsASubmoduleAtAnotherCommitUnlessAllIsIgnored() async throws {
        try repositoryWithASubmodule()
        try folder.git("commit", "-q", "--allow-empty", "-m", "another", in: "repo/sub")
        var words = await shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")

        // What the config says goes over .gitmodules.
        try folder.git("config", "--file", ".gitmodules", "submodule.sub.ignore", "none", in: "repo")
        try folder.git("config", "submodule.sub.ignore", "all", in: "repo")
        words = await shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")

        try folder.git("add", "sub", in: "repo")
        words = await shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")
    }
}
