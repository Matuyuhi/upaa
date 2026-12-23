import AppKit

/// The order of a window's tabs, with each project's side by side (#489).
extension TabbedWindow {
    /// The tabs by project, in no groups with tabs-by-project = false.
    var groups: TabGroups {
        let byProject = config().tabsByProject
        return TabGroups(tabs.map { byProject ? $0.project : nil }, folded: folded)
    }

    /// The groups as the keys that pick a tab go through them: they pass over the tabs put away, but nothing is put away
    /// along the top.
    var groupsShown: TabGroups {
        columns.splitViewItems[0].isCollapsed ? TabGroups(tabs.map(\.project), folded: []) : groups
    }

    /// A tab was dragged past so many others in its project, in the tab list or along the top. The tabs can have changed
    /// since the drag began.
    func moveTab(_ id: UUID, by places: Int) {
        guard let from = tabs.firstIndex(where: { $0.id == id }) else { return }
        let own = groups.groups.map(\.tabs).first { $0.contains(from) } ?? tabs.indices
        var order = Array(tabs.indices)
        order.insert(order.remove(at: from), at: min(max(own.lowerBound, from + places), own.upperBound - 1))
        arrange(order)
        refresh()
    }

    /// Puts the tabs in the order, given by their indices.
    func arrange(_ order: [Int]) {
        let current = tabs[selected]
        tabs = order.map { tabs[$0] }
        selected = tabs.firstIndex { $0 === current }!
    }

    /// Finds the tabs' projects and branches, and puts each project's tabs side by side (TabGroups).
    func group() {
        let before = tabs.map(\.project)
        for tab in tabs {
            tab.project = project(of: tab)
            // A folder not read yet leaves the last one's, so that the branch does not go and come back.
            let folder = tab.directory(of: tab.focus)
            if folder.map(checkouts.hasRead) != false { tab.checkout = folder.flatMap { checkouts[$0] } }
        }
        // The tab that shows is not put away by going to another project.
        if tabs[selected].project != before[selected] { folded.remove(tabs[selected].project) }
        if config().tabsByProject { arrange(TabGroups.order(of: tabs.map(\.project), before: before)) }
    }

    /// The repository of the first of the tab's folders that is in one, or until they are read, the one it was.
    private func project(of tab: Tab) -> Project? {
        for folder in tab.folders {
            guard checkouts.hasRead(folder) else { return tab.project }
            if let checkout = checkouts[folder] { return checkout.project }
        }
        return nil
    }
}
