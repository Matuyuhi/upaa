/// A row of the tab list.
enum TabListEntry: Equatable {
    case heading(TabListHeading)
    /// A tab, by its place among the window's.
    case tab(Int, TabList.Item)

    var isHeading: Bool {
        if case .heading = self { true } else { false }
    }

    /// Whether it is the same heading or tab, whatever it shows.
    func isSame(as other: TabListEntry) -> Bool {
        switch (self, other) {
        case (.heading(let heading), .heading(let other)): heading.project == other.project
        case (.tab(_, let item), .tab(_, let other)): item.id == other.id
        default: false
        }
    }
}
