/// A submodule that is checked out.
struct GitSubmodule {
    /// From the repository's root.
    var path: String
    /// Which of its changes git is set to leave out: none, untracked, dirty or all; nil when not set.
    var ignored: String?
}
