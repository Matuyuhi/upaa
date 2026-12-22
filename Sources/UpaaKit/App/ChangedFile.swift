/// A file the Changes panel lists: one that differs from HEAD, or one a commit changes.
struct ChangedFile: Equatable {
    var path: String
    var isNew: Bool
    /// A repository of its own (a submodule, or one git lists as a folder ending in /), which a click shows.
    var isRepository = false
}
