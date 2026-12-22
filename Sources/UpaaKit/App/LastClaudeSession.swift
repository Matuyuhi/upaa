import AppKit

/// A Claude Code session kept for the next launch (AppDelegate.keepClaudeSessions): its directory, where it was started,
/// its tab's colors, and, when its tab was split, which tab that was and where in it the session's pane was (#383).
struct LastClaudeSession {
    let session: String
    let cwd: String
    let colors: TabColors
    /// Names the tab among those kept; nil for a tab with one pane, and in an entry from before the splits were kept.
    let tab: String?
    /// The way to its pane from the tab's outermost split view.
    let places: [PanePlace]

    private static let sessionKey = "session"
    private static let cwdKey = "cwd"
    private static let tabKey = "tab"
    private static let placesKey = "places"

    init(session: String, cwd: String, colors: TabColors, tab: String?, places: [PanePlace]) {
        self.session = session
        self.cwd = cwd
        self.colors = colors
        self.tab = places.isEmpty ? nil : tab
        self.places = places
    }

    /// From an entry in the defaults; nil without a session and a directory. Places that cannot be read are left out.
    init?(entries: [String: String]) {
        guard let session = entries[Self.sessionKey], let cwd = entries[Self.cwdKey] else { return nil }
        let places = entries[Self.placesKey].flatMap { try? JSONDecoder().decode([PanePlace].self, from: Data($0.utf8)) }
        self.init(session: session, cwd: cwd, colors: TabColors(entries: entries), tab: entries[Self.tabKey],
                  places: places ?? [])
    }

    /// As the defaults keep it: only strings, as an older upaa reads them, which leaves out the entries it does not know.
    var entries: [String: String] {
        var entries = colors.entries
        entries[Self.sessionKey] = session
        entries[Self.cwdKey] = cwd
        entries[Self.tabKey] = tab
        if !places.isEmpty {
            // Sorted, so that the same places are the same string each time and are not written again.
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            entries[Self.placesKey] = (try? encoder.encode(places)).map { String(decoding: $0, as: UTF8.self) }
        }
        return entries
    }

    /// The sessions of each tab, in the order of the tabs' first ones.
    static func byTab(_ sessions: [LastClaudeSession]) -> [[LastClaudeSession]] {
        var tabs: [[LastClaudeSession]] = []
        for session in sessions {
            if let tab = session.tab, let index = tabs.firstIndex(where: { $0[0].tab == tab }) {
                tabs[index].append(session)
            } else {
                tabs.append([session])
            }
        }
        return tabs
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

/// How the sessions kept from one tab are laid out when it opens again.
indirect enum PaneTree {
    case pane(LastClaudeSession)
    case split(vertical: Bool, parts: [(tree: PaneTree, share: Double)])

    /// sessions has at least one. The panes that are not opened again (without Claude Code, or whose folder is gone)
    /// leave their room to the ones beside them. Sessions whose places do not fit together, as in a damaged record, are
    /// side by side.
    init(_ sessions: [LastClaudeSession], depth: Int = 0) {
        guard sessions.count > 1 else {
            self = .pane(sessions[0])
            return
        }
        let places = sessions.compactMap { $0.places.dropFirst(depth).first }
        guard places.count == sessions.count,
              places.allSatisfy({ $0.vertical == places[0].vertical && (0...1).contains($0.share) }) else {
            self = .split(vertical: true, parts: sessions.map { (.pane($0), 1) })
            return
        }
        let parts = Dictionary(grouping: sessions) { $0.places[depth].index }.sorted { $0.key < $1.key }.map(\.value)
        guard parts.count > 1 else {
            self.init(sessions, depth: depth + 1)
            return
        }
        self = .split(vertical: places[0].vertical, parts: parts.map {
            (PaneTree($0, depth: depth + 1), $0[0].places[depth].share)
        })
    }

    /// The view for a tab: the pane made for its session, or split views with the panes; nil when one could not be made.
    func view(_ pane: (LastClaudeSession) -> NSView?) -> NSView? {
        switch self {
        case .pane(let session): return pane(session)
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
