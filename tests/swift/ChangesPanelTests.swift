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
        panel.layoutSubtreeIfNeeded()
        return panel
    }

    /// The words the panel shows then.
    private func shown(_ repository: String) -> [String] { panel(repository).words }

    /// Waits until the panel shows the text. Its files are there once it is laid out.
    private func wait(for text: String, in panel: ChangesPanel) {
        wait(for: text) {
            panel.layoutSubtreeIfNeeded()
            return panel.words.contains(text)
        }
    }

    /// The button around the label with the text.
    private func button(_ text: String, in panel: ChangesPanel) throws -> Clickable {
        let label = try panel.label(text) as NSView
        return try XCTUnwrap(sequence(first: label) { $0.superview }.lazy.compactMap { $0 as? Clickable }.first)
    }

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

    /// In the row that is there, also while nothing changes in the repository, as after a commit of Claude Code's.
    func testACommitsAgeGoesOn() throws { // #785
        try folder.repository("repo")
        let panel = self.panel("repo")
        // After its hash.
        func age() -> String? { panel.words.last { $0.contains(" · ") } }
        let first = try XCTUnwrap(age())
        let row = try button(first, in: panel)
        wait(for: "other age than \(first)") {
            panel.refresh(directory: folder.path("repo"))
            return age() != first
        }
        XCTAssertTrue(try button(XCTUnwrap(age()), in: panel) === row, "in a new row, which loses a click")
    }

    /// The panel goes on under its menu, so the folder can change before the choice (#759).
    func testARepositoryChosenAfterTheFolderChangedLeavesThePanelAsItIs() throws {
        try folder.repository("repo")
        for name in ["first", "second"] { try folder.write("in \(name)\n", to: "repo/\(name).txt") }
        let panel = self.panel("repo")
        try button("second.txt", in: panel).onClick?()
        wait(for: "in second", in: panel)

        let item = NSMenuItem()
        item.representedObject = folder.path("other/inner")
        panel.chooseRepository(item)
        // A read that shows the third file comes after one that the choice would have started.
        try folder.write("in third\n", to: "repo/third.txt")
        panel.refresh(directory: folder.path("repo"))
        wait(for: "third.txt", in: panel)
        XCTAssertTrue(panel.words.contains("in second"), "\(panel.words)")
    }
    /// Making every row again held the window at each edit (#779).
    func testAnEditLeavesTheRowsItDoesNotChange() throws {
        try folder.repository("repo")
        for name in ["note", "other"] { try folder.write("after\n", to: "repo/\(name).txt") }
        let panel = self.panel("repo")
        let kept = ["Working Tree", "other.txt", "note.txt", "before", "after"]
        let views = try kept.map { try panel.label($0) }
        for (text, line) in [("after\nmore\n", "more"), ("top\nafter\nmore\n", "top")] {
            try folder.write(text, to: "repo/note.txt")
            panel.refresh(directory: folder.path("repo"))
            wait(for: line, in: panel)
            for (name, view) in zip(kept, views) { XCTAssertTrue(try panel.label(name) === view, name) }
        }
        let lines = Set(["before", "top", "after", "more"])
        XCTAssertEqual(panel.words.filter(lines.contains), ["before", "top", "after", "more"])
    }

    func testAFilesButtonFitsItsName() throws {
        try folder.repository("repo")
        let names = ["note.txt", "a-file-with-a-longer-name.swift", "日本語の名前.md"]
        for name in names { try folder.write("after\n", to: "repo/\(name)") }
        let panel = self.panel("repo")
        for name in names {
            let chip = try button(name, in: panel)
            XCTAssertEqual(chip.frame.width, chip.fittingSize.width, accuracy: 0.5, name)
            XCTAssertEqual(chip.frame.height, chip.fittingSize.height, accuracy: 0.5, name)
        }
    }
}
