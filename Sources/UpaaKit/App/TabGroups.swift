/// A window's tabs by project, as the tab list shows them (#489): each project's side by side under a heading, and those
/// outside a repository last. The tabs themselves are in this order (order), so that the tabs along the top, the keys
/// and the upaa command count them the same.
struct TabGroups {
    struct Group {
        /// nil for the tabs outside a repository.
        let project: Project?
        let tabs: Range<Int>
        /// Its tabs are put away under its heading.
        let folded: Bool
    }

    /// In the order shown. None while fewer than two projects have tabs: then the tabs are a plain list.
    let groups: [Group]
    /// The tabs not put away.
    let shown: [Int]

    /// projects are the tabs', in their order; folded are those the user put away.
    init(_ projects: [Project?], folded: Set<Project?>) {
        var groups: [Group] = []
        for (index, project) in projects.enumerated() where Self.areGrouped(projects) {
            if let last = groups.last, last.project == project {
                groups[groups.count - 1] = Group(project: project, tabs: last.tabs.lowerBound..<index + 1, folded: last.folded)
            } else {
                groups.append(Group(project: project, tabs: index..<index + 1, folded: folded.contains(project)))
            }
        }
        self.groups = groups
        let hidden = Set(groups.filter(\.folded).flatMap(\.tabs))
        shown = projects.indices.filter { !hidden.contains($0) }
    }

    private static func areGrouped(_ projects: [Project?]) -> Bool { Set(projects.compactMap { $0 }).count > 1 }

    /// The order that puts each project's tabs side by side, as indices of the tabs, whose projects were the ones in
    /// before. The projects keep their order, a new one comes after the one its tab was in, and a tab that comes to a
    /// project goes last in it.
    static func order(of projects: [Project?], before: [Project?]) -> [Int] {
        guard areGrouped(projects) else { return Array(projects.indices) }
        let known = Set(before)
        var ordered: [Project?] = []
        for last in before.filter({ $0 != nil }) + [nil] {
            let new = zip(projects, before).filter { $1 == last && !known.contains($0) }.map { $0.0 }
            for project in [last] + new where project != nil && projects.contains(project) && !ordered.contains(project) {
                ordered.append(project)
            }
        }
        return (ordered + [nil]).flatMap { project in
            let own = projects.indices.filter { projects[$0] == project }
            return own.filter { before[$0] == project } + own.filter { before[$0] != project }
        }
    }

    /// The order with the project's tabs moved by so many projects.
    func order(moving project: Project?, by places: Int) -> [Int] {
        var groups = self.groups
        guard let from = groups.firstIndex(where: { $0.project == project }), groups.indices.contains(from + places) else {
            return groups.flatMap(\.tabs)
        }
        groups.insert(groups.remove(at: from), at: from + places)
        return groups.flatMap(\.tabs)
    }

    /// The tab shown after the one at the index, and the one before it, going round at the ends.
    func next(after index: Int) -> Int? { shown.first { $0 > index } ?? shown.first }
    func previous(before index: Int) -> Int? { shown.last { $0 < index } ?? shown.last }
}
