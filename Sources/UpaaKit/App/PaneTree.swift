import AppKit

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
