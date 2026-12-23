import XCTest
@testable import UpaaKit

/// What is read of the repository that a tab's folder is in, against what git itself makes.
final class GitCheckoutTests: XCTestCase {
    private var folder: GitFolder!

    override func setUp() async throws { folder = try GitFolder() }

    override func tearDown() async throws { try folder.remove() }

    private func checkout(_ name: String) -> GitCheckout? { GitCheckout(of: folder.path(name)) }

    func testAFolderAnywhereInARepositoryHasItsNameAndBranch() throws {
        try folder.repository("repo")
        try FileManager.default.createDirectory(atPath: folder.path("repo/a/b"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: folder.path("link"), withDestinationPath: folder.path("repo/a"))
        let top = try XCTUnwrap(checkout("repo"))
        XCTAssertEqual(top.project.name, "repo")
        XCTAssertEqual(top.branch, "main")
        XCTAssertEqual(checkout("repo/a/b"), top)
        XCTAssertEqual(checkout("link/b"), top)
        // A folder that is gone, as a worktree Claude Code removed, is where it was.
        XCTAssertEqual(checkout("repo/gone"), top)

        try folder.git("checkout", "-q", "-b", "fix/some-thing", in: "repo")
        XCTAssertEqual(checkout("repo/a")?.branch, "fix/some-thing")
        try folder.git("checkout", "-q", "--detach", in: "repo")
        XCTAssertEqual(checkout("repo/a")?.project, top.project)
        XCTAssertNil(checkout("repo/a")?.branch)
    }

    func testARepositoryWithNoCommitYetHasItsBranch() throws {
        try folder.git("init", "-q", "-b", "start", "new", in: "")
        XCTAssertEqual(checkout("new")?.branch, "start")
    }

    func testAWorktreeIsItsRepositorysOnItsOwnBranch() throws {
        try folder.repository("repo")
        try folder.git("worktree", "add", "-q", "-b", "side", folder.path("elsewhere"), in: "repo")
        XCTAssertEqual(checkout("elsewhere")?.project, checkout("repo")?.project)
        XCTAssertEqual(checkout("elsewhere")?.branch, "side")

        for bare in ["bare.git", "around/.bare"] {
            try folder.git("clone", "-q", "--bare", folder.path("repo"), folder.path(bare), in: "")
            try folder.git("worktree", "add", "-q", folder.path(bare + "-tree"), "main", in: bare)
        }
        XCTAssertEqual(checkout("bare.git-tree")?.project.name, "bare")
        XCTAssertEqual(checkout("around/.bare-tree")?.project.name, "around")

        // One that keeps its .git elsewhere.
        try folder.git("init", "-q", "--separate-git-dir", folder.path("kept.git"), in: "repo")
        try folder.git("worktree", "add", "-q", "-b", "other", folder.path("another"), in: "repo")
        XCTAssertNotNil(checkout("repo"))
        XCTAssertEqual(checkout("another")?.project, checkout("repo")?.project)
    }

    func testASubmoduleIsARepositoryOfItsOwn() throws {
        try folder.repository("library")
        try folder.repository("repo")
        try folder.git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", folder.path("library"), "sub",
                       in: "repo")
        let sub = try XCTUnwrap(checkout("repo/sub"))
        XCTAssertEqual(sub.project.name, "sub")
        XCTAssertNotEqual(sub.project, checkout("repo")?.project)
        XCTAssertEqual(sub.branch, "main")
    }

    func testTheBranchIsAskedOfGitWhereItsFilesDoNotSay() throws {
        try folder.git("init", "-q", "-b", "main", "--ref-format=reftable", "tables", in: "")
        XCTAssertEqual(checkout("tables")?.branch, "main")
    }

    func testWhatIsNoRepositoryIsPassedOver() throws {
        XCTAssertNil(checkout(""))
        XCTAssertNil(GitCheckout(of: ""))
        XCTAssertNil(GitCheckout(of: "repo"))
        try folder.repository("repo")
        for text in [nil, "", "gitdir: ", "gitdir: /nowhere", "gitdir", "\u{0}\n\n", String(repeating: "gitdir: a", count: 9000)] {
            for place in ["repo/inside", "outside"] {
                try FileManager.default.createDirectory(atPath: folder.path(place), withIntermediateDirectories: true)
                if let text {
                    try folder.write(text, to: place + "/.git")
                } else {
                    try FileManager.default.createDirectory(atPath: folder.path(place + "/.git"), withIntermediateDirectories: true)
                }
            }
            XCTAssertEqual(checkout("repo/inside")?.project.name, "repo", text ?? "an empty folder")
            XCTAssertNil(checkout("outside"), text ?? "an empty folder")
            for place in ["repo/inside", "outside"] { try FileManager.default.removeItem(atPath: folder.path(place)) }
        }
    }
}
