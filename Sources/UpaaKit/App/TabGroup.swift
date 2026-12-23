/// One project's tabs among a window's (TabGroups).
struct TabGroup {
    /// nil for the tabs outside a repository.
    let project: Project?
    let tabs: Range<Int>
    /// Its tabs are put away under its heading.
    let folded: Bool
}
