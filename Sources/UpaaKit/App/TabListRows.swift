/// The tab list's rows: the tabs, and with the tabs grouped by project (TabGroups) a heading over each project's.
struct TabListRows {
    private(set) var all: [TabListEntry] = []
    var areGrouped: Bool { all.first?.isHeading == true }

    init(_ items: [TabList.Item], groups: [TabGroup]) {
        let tabs = items.enumerated().map { TabListEntry.tab($0, $1) }
        if groups.isEmpty { all = tabs }
        for group in groups {
            let waits = group.folded && items[group.tabs].contains(where: \.waiting)
            all.append(.heading(TabListHeading(project: group.project, tabs: group.tabs, folded: group.folded, waits: waits)))
            if !group.folded { all += tabs[group.tabs] }
        }
    }

    /// The tab's row, or the heading that it is put away under.
    func row(ofTab index: Int) -> Int? {
        all.firstIndex { if case .tab(index, _) = $0 { true } else { false } }
            ?? all.firstIndex { if case .heading(let heading) = $0 { heading.tabs.contains(index) } else { false } }
    }

    /// The rows of the tabs under the heading at the row.
    func tabs(under heading: Int) -> Range<Int> {
        heading + 1..<(all[(heading + 1)...].firstIndex(where: \.isHeading) ?? all.count)
    }

    /// The places that a dragged row can go to, each as the rows that are there now, its own included: a tab's are those
    /// in its project, and a heading's are the projects. The tabs outside a repository stay last, so theirs has none.
    func places(for row: Int) -> [Range<Int>] {
        guard all[row].isHeading else {
            let heading = all[..<row].lastIndex(where: \.isHeading) ?? -1
            return tabs(under: heading).map { $0..<$0 + 1 }
        }
        let places = all.indices.filter {
            if case .heading(let heading) = all[$0] { heading.project != nil } else { false }
        }.map { $0..<tabs(under: $0).upperBound }
        return places.contains { $0.contains(row) } ? places : []
    }

    mutating func move(from: Int, to: Int) { all.insert(all.remove(at: from), at: to) }

    mutating func remove(_ rows: Range<Int>) { all.removeSubrange(rows) }
}
