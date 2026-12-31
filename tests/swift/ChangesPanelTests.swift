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
    private func panel(_ repository: String) -> ChangesPanel {
        let panel = ChangesPanel(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        panel.refresh(directory: folder.path(repository))
        // Every repository has this row.
        wait(for: "Working Tree") { panel.words.contains("Working Tree") }
        return panel
    }

    /// The words the panel shows then.
    private func shown(_ repository: String) -> [String] { panel(repository).words }

    /// The window's appearance goes by its background, whatever the Mac's is, and changes while the panel is open (#517).
    func testTheDiffsBoxFollowsLightAndDarkMode() throws {
        try folder.repository("repo")
        try folder.write("after\n", to: "repo/note.txt")
        let panel = self.panel("repo")
        let box = try XCTUnwrap(panel.diffRows?.superview as? Fill)
        for mode in [NSAppearance.Name.darkAqua, .aqua] {
            panel.appearance = NSAppearance(named: mode)
            box.effectiveAppearance.performAsCurrentDrawingAppearance {
                XCTAssertEqual(box.color.configValue, NSColor.textBackgroundColor.configValue, mode.rawValue)
            }
        }
    }

    func testReadsWithoutTheProgramsARepositoryNames() throws {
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

        let words = shown("repo")
        XCTAssertFalse(FileManager.default.fileExists(atPath: ran))
        XCTAssertTrue(words.contains("note.txt"), "\(words)")
        XCTAssertTrue(words.contains("before") && words.contains("after"), "\(words)")
    }

    func testReadsWithTheUsersOwnFilter() throws {
        // The repository holds the text in capitals, which this filter writes, and the folder in small letters.
        try folder.git("config", "--global", "filter.capitals.clean", "tr a-z A-Z", in: "")
        try folder.repository("repo", "SAME\n")
        try folder.write("* filter=capitals\n", to: "repo/.git/info/attributes")
        try folder.write("same\n", to: "repo/note.txt")
        var words = shown("repo")
        XCTAssertFalse(words.contains("note.txt"), "\(words)")

        // Also when the repository names another one in its place.
        try folder.git("config", "filter.capitals.clean", "cat", in: "repo")
        words = shown("repo")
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

    func testListsASubmoduleWithChangedFiles() throws {
        try repositoryWithASubmodule()
        var words = shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")

        try folder.write("after\n", to: "repo/sub/note.txt")
        words = shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")

        try folder.git("config", "--file", ".gitmodules", "submodule.sub.ignore", "dirty", in: "repo")
        words = shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")
    }

    func testListsASubmoduleAtAnotherCommitUnlessAllIsIgnored() throws {
        try repositoryWithASubmodule()
        try folder.git("commit", "-q", "--allow-empty", "-m", "another", in: "repo/sub")
        var words = shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")

        // What the config says goes over .gitmodules.
        try folder.git("config", "--file", ".gitmodules", "submodule.sub.ignore", "none", in: "repo")
        try folder.git("config", "submodule.sub.ignore", "all", in: "repo")
        words = shown("repo")
        XCTAssertFalse(words.contains("sub"), "\(words)")

        try folder.git("add", "sub", in: "repo")
        words = shown("repo")
        XCTAssertTrue(words.contains("sub"), "\(words)")
    }

    /// Also while nothing changes in the repository, as after a commit of Claude Code's.
    func testACommitsAgeGoesOn() throws {
        try folder.repository("repo")
        let panel = self.panel("repo")
        // After its hash.
        func age() -> String? { panel.words.last { $0.contains(" · ") } }
        let first = try XCTUnwrap(age())
        wait(for: "other age than \(first)") {
            panel.refresh(directory: folder.path("repo"))
            return age() != first
        }
    }

    /// The panel goes on under its menu, so the folder can change before the choice (#759).
    func testARepositoryChosenAfterTheFolderChangedLeavesThePanelAsItIs() throws {
        try folder.repository("repo")
        for name in ["first", "second"] { try folder.write("in \(name)\n", to: "repo/\(name).txt") }
        let panel = self.panel("repo")
        let chip = try sequence(first: panel.label("second.txt") as NSView) { $0.superview }.lazy.compactMap { $0 as? Clickable }.first
        chip?.onClick?()
        wait(for: "diff of the second file") { panel.words.contains("in second") }

        let item = NSMenuItem()
        item.representedObject = folder.path("other/inner")
        panel.chooseRepository(item)
        // A read that shows the third file comes after one that the choice would have started.
        try folder.write("in third\n", to: "repo/third.txt")
        panel.refresh(directory: folder.path("repo"))
        wait(for: "third file") { panel.words.contains("third.txt") }
        XCTAssertTrue(panel.words.contains("in second"), "\(panel.words)")
    }
}
