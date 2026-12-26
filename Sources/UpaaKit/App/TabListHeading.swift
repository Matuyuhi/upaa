/// What the tab list's heading for a project says.
struct TabListHeading: Equatable {
    /// nil for the tabs outside a repository.
    let project: Project?
    /// Its tabs, by their places among the window's.
    let tabs: Range<Int>
    /// Its tabs are put away under it.
    let folded: Bool
    /// They are, and a Claude Code in one of them waits for the user.
    let waits: Bool

    var name: String { project?.name ?? String(localized: "Other") }
}
