/// What the Changes panel shows of a folder: the repositories, the latest commits, and the files and diff of the one
/// picked (GitChanges+Read reads it).
struct GitChanges: Equatable {
    /// The folder's repository, or the folder when it is not in one: what the repositories' names start from.
    var home: String
    var repositories: [GitRepository]
    /// The repository shown.
    var root: String
    var branch: String?
    /// The branch of the folder's repository, for the window, which names the folder.
    var folderBranch: String?
    /// How many files the working tree changes.
    var changed: Int
    var commits: [GitCommit]
    /// Whether the repository has commits before the ones listed.
    var more: Bool
    /// The commit whose files show, or nil for the working tree's.
    var commit: String?
    var files: [ChangedFile]
    var selected: String?
    var whole: Bool
    var diff: [DiffLine]
    /// Whether the diff has more lines than it shows.
    var cut: Bool

    /// Shows at most this many lines of a diff, so a huge file does not stall the window.
    static let maxDiffLines = 400
    /// How many commits are listed, and how many more each press of Earlier Commits lists.
    static let commitStep = 5
}
