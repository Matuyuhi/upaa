import XCTest
@testable import UpaaKit

/// What is read of a folder's repositories (GitChanges+Read): the commits, the files and the diff the panel shows.
final class GitChangesTests: XCTestCase {
    private var folder: GitFolder!

    override func setUp() async throws { folder = try GitFolder() }

    override func tearDown() async throws { try folder.remove() }

    private func read(_ name: String, chosen: (home: String, path: String)? = nil, selected: String? = nil, commit: String? = nil,
                      limit: Int = GitChanges.commitStep, shown: String? = nil, whole: Bool = false) throws -> GitChanges {
        try XCTUnwrap(GitChanges.read(directory: folder.path(name), chosen: chosen, selected: selected, commit: commit,
                                      limit: limit, shown: shown, whole: whole))
    }

    private func texts(_ changes: GitChanges) -> [String] {
        changes.diff.map { String($0.text) }
    }

    func testACommitPickedShowsItsOwnFilesUntilItIsNoLongerListed() throws {
        try folder.repository("repo")
        try folder.write("committed\n", to: "repo/note.txt")
        try folder.git("commit", "-qam", "second", in: "repo")
        try folder.write("new\n", to: "repo/other.txt")

        let working = try read("repo")
        XCTAssertNil(working.commit)
        XCTAssertEqual(working.files, [ChangedFile(path: "other.txt", isNew: true)])
        XCTAssertEqual(working.commits.map(\.subject), ["second", "first"])

        let picked = try read("repo", commit: working.commits[0].hash)
        XCTAssertEqual(picked.commit, working.commits[0].hash)
        XCTAssertEqual(picked.files, [ChangedFile(path: "note.txt", isNew: false)])
        XCTAssertEqual(texts(picked), ["@@ -1 +1 @@", "-before", "+committed"])
        XCTAssertEqual(picked.changed, 1, "the working tree's count stays")

        let gone = try read("repo", commit: "0000000")
        XCTAssertNil(gone.commit)
        XCTAssertEqual(gone.files, working.files)
    }

    func testAMergeShowsWhatItBroughtToItsBranch() throws {
        try folder.repository("repo")
        try folder.git("checkout", "-q", "-b", "side", in: "repo")
        try folder.write("side\n", to: "repo/side.txt")
        try folder.git("add", ".", in: "repo")
        try folder.git("commit", "-qm", "side", in: "repo")
        try folder.git("checkout", "-q", "main", in: "repo")
        try folder.write("main\n", to: "repo/note.txt")
        try folder.git("commit", "-qam", "main", in: "repo")
        try folder.git("merge", "-q", "-m", "merge", "side", in: "repo")
        let merge = try XCTUnwrap(try read("repo").commits.first { $0.subject == "merge" })
        XCTAssertEqual(try read("repo", commit: merge.hash).files, [ChangedFile(path: "side.txt", isNew: false)])
    }

    func testListsAsManyCommitsAsAskedAndSaysWhetherThereAreMore() throws {
        try folder.repository("repo")
        for number in 2...7 { try folder.git("commit", "-q", "--allow-empty", "-m", "\(number)", in: "repo") }
        let root = try read("repo").root
        for (limit, shown, count, more) in [(6, root, 6, true), (7, root, 7, false), (8, root, 7, false),
                                            // Another repository than the one shown lists from the start.
                                            (8, "/elsewhere", GitChanges.commitStep, true)] {
            let changes = try read("repo", limit: limit, shown: shown)
            XCTAssertEqual(changes.commits.count, count, "\(limit) of \(shown)")
            XCTAssertEqual(changes.more, more, "\(limit) of \(shown)")
        }
    }

    func testEachLineOfADiffOpensTheFileWhereItIs() throws {
        // Two places, the second one line further down in the file than in the last commit.
        var lines = (1...20).map(String.init)
        try folder.repository("repo", lines.joined(separator: "\n") + "\n")
        lines[14] = "15!"
        lines[4] = "5!"
        lines.insert("added", at: 5)
        try folder.write(lines.joined(separator: "\n") + "\n", to: "repo/note.txt")
        XCTAssertEqual(try read("repo").diff.map { "\($0.line ?? 0) \($0.text)" }, [
            "2 @@ -2,7 +2,8 @@", "2  2", "3  3", "4  4", "5 -5", "5 +5!", "6 +added", "7  6", "8  7", "9  8",
            "13 @@ -12,7 +13,7 @@", "13  12", "14  13", "15  14", "16 -15", "16 +15!", "17  16", "18  17", "19  18",
        ])

        // A deleted file opens at its first line.
        try folder.repository("deleted", "a\nb\n")
        try FileManager.default.removeItem(atPath: folder.path("deleted/note.txt"))
        let deleted = try read("deleted")
        XCTAssertEqual(texts(deleted), ["@@ -1,2 +0,0 @@", "-a", "-b"])
        XCTAssertEqual(deleted.diff.map(\.line), [1, 1, 1])
    }

    func testALongDiffIsCutAndSaysSo() throws {
        try folder.repository("repo")
        // A new file's diff is its lines and the hunk's line over them.
        let fits = GitChanges.maxDiffLines - 1
        for (lines, whole, cut) in [(fits, false, false), (fits + 1, false, true), (fits - 1, true, false), (fits, true, true)] {
            // The whole diff also has the file's name.
            try folder.write(String(repeating: "x\n", count: lines), to: "repo/long.txt")
            let changes = try read("repo", whole: whole)
            XCTAssertEqual(changes.diff.count, GitChanges.maxDiffLines, "\(lines) lines, whole: \(whole)")
            XCTAssertEqual(changes.cut, cut, "\(lines) lines, whole: \(whole)")
        }
        // The first file fills it, and the next is left out.
        try folder.write(String(repeating: "x\n", count: fits - 1), to: "repo/long.txt")
        try folder.write("new\n", to: "repo/more.txt")
        let changes = try read("repo", whole: true)
        XCTAssertEqual(changes.diff.count, GitChanges.maxDiffLines)
        XCTAssertTrue(changes.cut)
    }

    func testTheWholeDiffHasEveryFileUnderItsName() throws {
        try folder.repository("repo")
        try folder.write("after\n", to: "repo/note.txt")
        try folder.write("new\n", to: "repo/other.txt")
        let changes = try read("repo", selected: "other.txt", whole: true)
        XCTAssertEqual(texts(changes), ["note.txt", "@@ -1 +1 @@", "-before", "+after", "other.txt", "@@ -0,0 +1 @@", "+new"])
        XCTAssertEqual(changes.diff.filter { $0.line == nil }.map(\.file), ["note.txt", "other.txt"])
        XCTAssertEqual(texts(try read("repo", selected: "other.txt")), ["@@ -0,0 +1 @@", "+new"])
    }

    func testAFileIsListedByThePathThatDiffersFromTheLastCommit() throws {
        let note = "repo/note.txt", moved = "repo/moved.txt"
        let cases: [(name: String, change: () throws -> Void, files: [ChangedFile])] = [
            ("moved", { try self.folder.git("mv", "note.txt", "moved.txt", in: "repo") },
             [ChangedFile(path: "moved.txt", isNew: false)]),
            ("moved, then deleted", { try FileManager.default.removeItem(atPath: self.folder.path(moved)) },
             [ChangedFile(path: "note.txt", isNew: false)]),
            ("put back", { try self.folder.git("reset", "-q", "--hard", in: "repo") }, []),
            ("deleted", { try FileManager.default.removeItem(atPath: self.folder.path(note)) },
             [ChangedFile(path: "note.txt", isNew: false)]),
            ("added, then deleted", {
                try self.folder.git("reset", "-q", "--hard", in: "repo")
                try self.folder.write("new\n", to: moved)
                try self.folder.git("add", ".", in: "repo")
                try FileManager.default.removeItem(atPath: self.folder.path(moved))
            }, []),
        ]
        try folder.repository("repo")
        for (name, change, files) in cases {
            try change()
            XCTAssertEqual(try read("repo").files, files, name)
        }
    }

    func testACommitsFileKeepsItsNameInJapanese() throws {
        try folder.repository("repo")
        try folder.write("new\n", to: "repo/日本語.txt")
        try folder.git("add", ".", in: "repo")
        try folder.git("commit", "-qm", "second", in: "repo")
        let changes = try read("repo", commit: try read("repo").commits[0].hash)
        XCTAssertEqual(changes.files, [ChangedFile(path: "日本語.txt", isNew: false)])
        XCTAssertEqual(texts(changes), ["@@ -0,0 +1 @@", "+new"])
    }

    func testWindowsLineEndingsEndALineOfTheDiffToo() throws {
        try folder.repository("repo", "one\r\ntwo\r\n")
        try folder.write("one\r\n2\r\n", to: "repo/note.txt")
        XCTAssertEqual(try read("repo").diff.map { "\($0.line ?? 0) \($0.text)" },
                       ["1 @@ -1,2 +1,2 @@", "1  one", "2 -two", "2 +2"])
    }

    /// To git, brackets in a path can stand for one of the characters in them.
    func testAFileWithBracketsInItsNameHasOnlyItsOwnDiff() throws {
        try folder.repository("repo")
        for name in ["[id].txt", "i.txt"] { try folder.write("before\n", to: "repo/" + name) }
        try folder.git("add", ".", in: "repo")
        try folder.git("commit", "-qm", "second", in: "repo")
        for name in ["[id].txt", "i.txt"] { try folder.write("after\n", to: "repo/" + name) }
        XCTAssertEqual(texts(try read("repo", selected: "[id].txt")), ["@@ -1 +1 @@", "-before", "+after"])
    }

    func testADiffShowsWhateverWayTheEnvironmentHasGitReadPaths() throws {
        try folder.repository("repo")
        try folder.write("after\n", to: "repo/note.txt")
        for variable in ["GIT_GLOB_PATHSPECS", "GIT_ICASE_PATHSPECS", "GIT_NOGLOB_PATHSPECS"] {
            setenv(variable, "1", 1)
            defer { unsetenv(variable) }
            XCTAssertEqual(texts(try read("repo")), ["@@ -1 +1 @@", "-before", "+after"], variable)
        }
    }

    func testTheBranchIsNamedAlsoBeforeTheFirstCommitAndNotOnADetachedHead() throws {
        try FileManager.default.createDirectory(atPath: folder.path("empty"), withIntermediateDirectories: true)
        try folder.git("init", "-q", "-b", "topic", in: "empty")
        XCTAssertEqual(try read("empty").branch, "topic")
        XCTAssertEqual(GitChanges.branch(in: folder.path("empty")), "topic")

        // With another branch as its upstream, which git writes after the name.
        try folder.repository("repo")
        try folder.git("checkout", "-q", "--track", "-b", "fix/dots", "main", in: "repo")
        XCTAssertEqual(try read("repo").branch, "fix/dots")
        XCTAssertEqual(GitChanges.branch(in: folder.path("repo")), "fix/dots")

        try folder.git("checkout", "-q", "--detach", in: "repo")
        XCTAssertNil(try read("repo").branch)
        XCTAssertNil(GitChanges.branch(in: folder.path("repo")))
        XCTAssertNil(GitChanges.branch(in: folder.path("")))
    }

    func testAFolderOfRepositoriesShowsTheFirstUntilAnotherIsChosenThere() throws {
        XCTAssertNil(GitChanges.read(directory: folder.path(""), chosen: nil, selected: nil, commit: nil, limit: 1, shown: nil, whole: false))
        try folder.repository("one")
        try folder.repository("two")
        let first = try read("")
        XCTAssertEqual(first.repositories.map(\.name), ["one", "two"])
        XCTAssertEqual(first.repositories.map(\.kind), [.inside, .inside])
        XCTAssertEqual(first.root, first.repositories[0].path)
        XCTAssertNil(first.folderBranch)

        let second = first.repositories[1].path
        XCTAssertEqual(try read("", chosen: (home: first.home, path: second)).root, second)
        // Chosen from another folder.
        XCTAssertEqual(try read("", chosen: (home: "/elsewhere", path: second)).root, first.root)
    }
}
