import Foundation

/// A git repository as the tabs are grouped by (#489), the same for all its worktrees.
struct Project: Hashable, Codable {
    /// The folder git keeps the repository in (its .git, or a bare repository), which the worktrees share.
    let path: String

    /// The name of the folder around .git (or .bare), or a bare repository's own without its .git ending.
    var name: String {
        let path = self.path as NSString
        if path.lastPathComponent.hasPrefix(".") { return (path.deletingLastPathComponent as NSString).lastPathComponent }
        return path.pathExtension == "git" ? (path.lastPathComponent as NSString).deletingPathExtension : path.lastPathComponent
    }
}
