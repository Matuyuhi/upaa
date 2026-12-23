import AppKit

/// A pane kept for the next launch (AppDelegate.keepPanes): the Claude Code session in it, or none for a shell, its
/// directory (where the session was started), its window, its tab and the tab's colors, and, when the tab was split, where
/// in it the pane was (#383). What ran in a shell is not kept: it opens again as a new one.
struct LastPane {
    let session: String?
    var cwd: String
    let colors: TabColors
    /// Its window's number (TabbedWindow.number): 0, the first one's, in an entry from before the windows were kept, whose
    /// tabs all open in one window as they did then (#436).
    let window: Int
    /// Names the tab, as its entry in File > Recent Tabs does (ClosedTabs.Tab.id); nil in an entry from before the splits
    /// were kept.
    let tab: String?
    /// Which of the tab's panes it is, from left to right, top to bottom.
    let index: Int
    /// The way to its pane from the tab's outermost split view.
    let places: [PanePlace]
    /// The repository its tab was grouped under, so that the tab opens at its place among that one's before its folder is
    /// read again (#489); nil outside one, and in an entry from before it.
    let project: Project?
    /// Where its window was, and its size; nil in full screen, and in an entry from before this was kept (#511).
    var frame: NSRect?
    /// What shows above its new shell (ClosedTabs.take), which its entry does not have.
    var screen: [UInt8] = []
    /// Whether it gets the keyboard when its tab opens again. Of the panes from last time, only the one that had its
    /// window's does, in the tab that is selected again (#511); none in entries from before this was kept.
    var focused = false

    private static let sessionKey = "session"
    private static let cwdKey = "cwd"
    private static let windowKey = "window"
    private static let tabKey = "tab"
    private static let indexKey = "index"
    private static let placesKey = "places"
    private static let projectKey = "project"
    private static let focusedKey = "focused"
    private static let frameKey = "frame"
    /// The furthest from the main screen that the system puts a window, in points (NSWindow).
    private static let farthest: CGFloat = 16_000

    init(session: String?, cwd: String, colors: TabColors, window: Int, tab: String?, index: Int, places: [PanePlace],
         project: Project? = nil) {
        self.session = session
        self.cwd = cwd
        self.colors = colors
        self.window = window
        self.tab = tab
        self.index = index
        self.places = places
        self.project = project
    }

    /// From an entry in the defaults; nil without a directory. Places that cannot be read are left out.
    init?(entries: [String: String]) {
        guard let cwd = entries[Self.cwdKey] else { return nil }
        let places = entries[Self.placesKey].flatMap { try? JSONDecoder().decode([PanePlace].self, from: Data($0.utf8)) }
        self.init(session: entries[Self.sessionKey], cwd: cwd, colors: TabColors(entries: entries),
                  window: entries[Self.windowKey].flatMap(Int.init) ?? 0, tab: entries[Self.tabKey],
                  index: entries[Self.indexKey].flatMap(Int.init) ?? 0, places: places ?? [],
                  project: entries[Self.projectKey].map(Project.init(path:)))
        focused = entries[Self.focusedKey] != nil
        frame = entries[Self.frameKey].flatMap(Self.frame(from:))
    }

    /// nil when no window could be there.
    private static func frame(from entry: String) -> NSRect? {
        let frame = NSRectFromString(entry)
        let size = frame.size
        let near = [frame.origin.x, frame.origin.y, size.width, size.height].allSatisfy { abs($0) <= farthest }
        return near && size.width > 0 && size.height > 0 ? frame : nil
    }

    /// As the defaults keep it: only strings, as an older upaa reads them, which passes over what it does not know, a
    /// shell too.
    var entries: [String: String] {
        var entries = colors.entries
        entries[Self.sessionKey] = session
        entries[Self.cwdKey] = cwd
        entries[Self.tabKey] = tab
        entries[Self.projectKey] = project?.path
        if window > 0 { entries[Self.windowKey] = String(window) }
        if index > 0 { entries[Self.indexKey] = String(index) }
        if focused { entries[Self.focusedKey] = "yes" }
        entries[Self.frameKey] = frame.map(NSStringFromRect)
        if !places.isEmpty {
            // Sorted, so that the same places are the same string each time and are not written again.
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            entries[Self.placesKey] = (try? encoder.encode(places)).map { String(decoding: $0, as: UTF8.self) }
        }
        return entries
    }

    /// The pane with its own of its tab's screens (ClosedTabs.take).
    func with(_ screens: [[UInt8]]) -> LastPane {
        var pane = self
        if screens.indices.contains(index) { pane.screen = screens[index] }
        return pane
    }

    /// The panes still offered once a tab of theirs opens from File > Recent Tabs: with it from a file that kept one pane of
    /// it (ClosedTabs.Tab.panesToOpen), those that were beside that one, with their screens, which went with the tab.
    static func offered(_ panes: [LastPane], without opened: ClosedTabs.Tab, screens: [[UInt8]]) -> [LastPane] {
        let back = Set(opened.panesToOpen(with: screens).map(\.index))
        return panes.compactMap { pane in
            guard pane.tab == opened.id.uuidString else { return pane }
            return back.contains(pane.index) ? nil : pane.with(screens)
        }
    }

    /// The panes of each tab, in the order of the tabs' first ones.
    static func byTab(_ panes: [LastPane]) -> [[LastPane]] {
        var tabs: [[LastPane]] = []
        for pane in panes {
            if let tab = pane.tab, let index = tabs.firstIndex(where: { $0[0].tab == tab }) {
                tabs[index].append(pane)
            } else {
                tabs.append([pane])
            }
        }
        return tabs
    }

    /// The tabs of each window, in the order of the windows' first ones.
    static func byWindow(_ tabs: [[LastPane]]) -> [[[LastPane]]] {
        var windows: [[[LastPane]]] = []
        for tab in tabs {
            if let index = windows.firstIndex(where: { $0[0][0].window == tab[0].window }) {
                windows[index].append(tab)
            } else {
                windows.append([tab])
            }
        }
        return windows
    }

    /// The numbers of the open windows that the tabs of the windows with these numbers open in, nil for a new one: the
    /// empty window with the same number, which upaa opened at launch or the system brought back where it was, or else, for
    /// the first without one, the key window unless other tabs open there.
    static func windows(for numbers: [Int], empty: [Int], key: Int) -> [Int?] {
        var keyIsFree = !(empty.contains(key) && numbers.contains(key))
        return numbers.map { number in
            if empty.contains(number) { return number }
            defer { keyIsFree = false }
            return keyIsFree ? key : nil
        }
    }

    /// Where the window goes that a window's tabs open in: where theirs was (#511), but one in use stays where it is.
    static func frame(for tabs: [[LastPane]], inUse: Bool) -> NSRect? {
        inUse ? nil : tabs[0][0].frame
    }

    /// The panes left to open again, by tab, without the sessions that run again already and those whose folder is gone
    /// (a worktree removed), which have no conversation to resume in; the shells beside them go with the tab's last one.
    /// A shell whose folder is gone opens in the folder of its tab's first session, or at home.
    static func left(of panes: [LastPane], running: Set<String>,
                     exists: (String) -> Bool = { _ in true }) -> [[LastPane]] {
        byTab(panes).compactMap { tab in
            let left = tab.filter { pane in pane.session.map { !running.contains($0) && exists(pane.cwd) } ?? true }
            let folder = left.first { $0.session != nil }?.cwd
            guard folder != nil || tab.allSatisfy({ $0.session == nil }) else { return nil }
            return left.map { pane in
                var pane = pane
                if !exists(pane.cwd) { pane.cwd = folder ?? NSHomeDirectory() }
                return pane
            }
        }
    }

    /// What the next launch offers: the panes open now, and after them, of the tabs offered and not opened again, those
    /// with a session, up to limit sessions, since they add up from one launch to the next. The others give way to the
    /// open ones and stay in File > Recent Tabs; with none open, all that was offered still is (#422).
    static func kept(open: [LastPane], offered: [[LastPane]], limit: Int) -> [LastPane] {
        guard !open.isEmpty else { return Array(offered.joined()) }
        return open + first(limit, of: offered.filter { $0.contains { $0.session != nil } }.flatMap { $0 })
    }

    /// The first panes, up to and with those beside the last of limit sessions.
    static func first(_ limit: Int, of panes: [LastPane]) -> [LastPane] {
        var sessions = 0
        return Array(panes.prefix(while: {
            if $0.session != nil { sessions += 1 }
            return sessions <= limit
        }))
    }
}

/// Where a pane, or a split view with panes, is in the split view around it.
struct PanePlace: Codable, Equatable {
    /// Whether that split view lays its parts out side by side.
    let vertical: Bool
    let index: Int
    /// How much of the length of that split view's parts it takes, from 0 to 1.
    let share: Double

    /// The way from top, a tab's outermost split view, to a view in it; none when the view is top itself.
    static func way(to view: NSView, in top: NSView) -> [PanePlace] {
        guard view !== top, let split = view.superview as? NSSplitView,
              let index = split.arrangedSubviews.firstIndex(of: view) else { return [] }
        let lengths = split.arrangedSubviews.map { split.isVertical ? $0.frame.width : $0.frame.height }
        let total = lengths.reduce(0, +)
        let share = total > 0 ? lengths[index] / total : 1 / CGFloat(lengths.count)
        return way(to: split, in: top) + [PanePlace(vertical: split.isVertical, index: index, share: share)]
    }
}

/// How the panes kept from one tab are laid out when it opens again.
indirect enum PaneTree {
    case pane(LastPane)
    case split(vertical: Bool, parts: [(tree: PaneTree, share: Double)])

    /// panes has at least one. Those that are not opened again (LastPane.left) leave their room to the ones beside them.
    /// Panes whose places do not fit together, as in a damaged record, are side by side.
    init(_ panes: [LastPane], depth: Int = 0) {
        guard panes.count > 1 else {
            self = .pane(panes[0])
            return
        }
        let places = panes.compactMap { $0.places.dropFirst(depth).first }
        guard places.count == panes.count,
              places.allSatisfy({ $0.vertical == places[0].vertical && (0...1).contains($0.share) }) else {
            self = .split(vertical: true, parts: panes.map { (.pane($0), 1) })
            return
        }
        let parts = Dictionary(grouping: panes) { $0.places[depth].index }.sorted { $0.key < $1.key }.map(\.value)
        guard parts.count > 1 else {
            self.init(panes, depth: depth + 1)
            return
        }
        self = .split(vertical: places[0].vertical, parts: parts.map {
            (PaneTree($0, depth: depth + 1), $0[0].places[depth].share)
        })
    }

    /// The view for a tab: what pane makes for its one, or split views with the panes; nil when one could not be made.
    func view(_ pane: (LastPane) -> NSView?) -> NSView? {
        switch self {
        case .pane(let kept): return pane(kept)
        case .split(let vertical, let parts):
            let split = PaneSplit(vertical: vertical)
            for part in parts {
                guard let view = part.tree.view(pane) else { return nil }
                split.addArrangedSubview(view)
            }
            return split
        }
    }

    /// Gives the split views in the view made of this tree the sizes they had, the outer first, since its sizes set the
    /// inner ones'.
    func size(_ view: NSView) {
        guard case .split(_, let parts) = self, let split = view as? NSSplitView else { return }
        split.setShares(parts.map(\.share))
        for (view, part) in zip(split.arrangedSubviews, parts) { part.tree.size(view) }
    }
}

extension NSSplitView {
    /// Sizes the parts by their shares of the length, which need not add up to 1.
    func setShares(_ shares: [Double]) {
        (window?.contentView ?? self).layoutSubtreeIfNeeded()
        let total = CGFloat(shares.reduce(0, +))
        guard total > 0 else { return }
        let length = (isVertical ? bounds.width : bounds.height) - CGFloat(shares.count - 1) * dividerThickness
        var before: CGFloat = 0
        let ends = shares.dropLast().enumerated().map { index, share -> CGFloat in
            before += CGFloat(share)
            return length * before / total + CGFloat(index) * dividerThickness
        }
        // A divider stops at the next one, so each moves as far as it can, and then from the last one back all the way.
        for index in Array(ends.indices) + ends.indices.reversed() { setPosition(ends[index], ofDividerAt: index) }
    }
}
