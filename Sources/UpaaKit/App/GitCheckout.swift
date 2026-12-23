import Foundation

/// The repository a folder is in, and the branch checked out there. It is read from git's own files: every tab's folders
/// are read every few seconds, and starting a git for each takes far longer (#489).
struct GitCheckout: Equatable {
    let project: Project
    /// nil on a detached HEAD.
    let branch: String?

    /// What stands before the path in a worktree's or a submodule's .git, which is a file.
    private static let link = "gitdir: "
    /// What stands before the branch's name in HEAD.
    private static let branchPrefix = "ref: refs/heads/"
    /// The branch HEAD names in a repository whose branches are in a reftable, where only git finds the real one.
    private static let elsewhere = ".invalid"
    /// The most of a file that is read: more than one line with the longest path takes.
    private static let longestLine = 4096

    /// nil when the folder is not in a repository. As git does, looks for .git in the folder, then in each one around it.
    init?(of folder: String) {
        guard folder.hasPrefix("/") else { return nil }
        let folders = sequence(first: Self.resolved(folder)) { $0 == "/" ? nil : ($0 as NSString).deletingLastPathComponent }
        guard let (top, git, head) = folders.lazy.compactMap({ top -> (String, String, String)? in
            let own = Self.path(".git", in: top)
            let link = Self.line(of: own).flatMap { $0.hasPrefix(Self.link) ? String($0.dropFirst(Self.link.count)) : nil }
            let git = link.map { Self.path($0, in: top) } ?? own
            return Self.line(of: Self.path("HEAD", in: git)).map { (top, git, $0) }
        }).first(where: { _ in true }) else { return nil }
        // Only a worktree's folder in the repository has this file, which says where the repository's own is.
        let shared = Self.line(of: Self.path("commondir", in: git)).map { Self.path($0, in: git) }
        let repository = Self.resolved(shared ?? git)
        project = Project(path: repository, name: shared == nil ? (top as NSString).lastPathComponent : Self.name(of: repository))
        let named = head.hasPrefix(Self.branchPrefix) ? String(head.dropFirst(Self.branchPrefix.count)) : nil
        branch = named == Self.elsewhere ? GitChanges.branch(in: folder) : named
    }

    /// The name of the repository kept in the folder: that of the folder around .git (or .bare), or a bare one's own
    /// without its .git ending.
    private static func name(of repository: String) -> String {
        let path = repository as NSString
        if path.lastPathComponent.hasPrefix(".") { return (path.deletingLastPathComponent as NSString).lastPathComponent }
        return path.pathExtension == "git" ? (path.lastPathComponent as NSString).deletingPathExtension : path.lastPathComponent
    }

    /// The path without links, so that two paths to one repository are the same project.
    private static func resolved(_ path: String) -> String { (path as NSString).resolvingSymlinksInPath }

    private static func path(_ path: String, in folder: String) -> String {
        path.hasPrefix("/") ? path : (folder as NSString).appendingPathComponent(path)
    }

    /// The file's first line, or nil when there is none, as in a folder. Something else in its place (a pipe) is not
    /// waited for.
    private static func line(of path: String) -> String? {
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var bytes = [UInt8](repeating: 0, count: longestLine)
        let count = read(file, &bytes, bytes.count)
        guard count > 0 else { return nil }
        return bytes.prefix(count).split(separator: UInt8(ascii: "\n")).first.map { String(decoding: $0, as: UTF8.self) }
    }
}
