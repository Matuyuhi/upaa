/// A git repository as the tabs are grouped by (#489), the same for all its worktrees.
struct Project: Hashable {
    /// The folder git keeps the repository in (its .git, or a bare repository), which the worktrees share.
    let path: String
    /// The name of the repository's own folder, also in a worktree.
    let name: String
}
