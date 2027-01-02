import AppKit

/// The split between a tab's panes (A3, 6): a line of the design's color, kept below the toolbar, and short of the
/// ends of the panes beside it. It knows all of its parts, and has those in it that show a pane: one whose panes are all
/// folded (#815) is taken out, at the size it has, and its place and its share of the length are kept here.
final class PaneSplit: NSSplitView {
    /// A pane, what holds a zoomed one's place, or another split, and how much of the length it has beside the others.
    private struct Part {
        var view: NSView
        var share: Double
    }

    private var all: [Part] = []
    var parts: [NSView] { all.map(\.view) }

    /// How far a line between panes side by side stops short of their top and bottom (A3, 6).
    private static let lineInset: CGFloat = 6
    /// A divider let go where a part has less than this of the length folds that part, as a sidebar's goes when its edge is
    /// pulled in.
    private static let foldingShare = 0.05

    convenience init(vertical: Bool) {
        self.init(frame: .zero)
        isVertical = vertical
        dividerStyle = .thin
    }

    // MARK: The parts

    /// The split that the view is a part of: this one, or one in it.
    func split(with view: NSView) -> PaneSplit? {
        if parts.contains(where: { $0 === view }) { return self }
        return parts.lazy.compactMap { ($0 as? PaneSplit)?.split(with: view) }.first
    }

    /// Adds a part after the other one, or else at the end, with the mean of the shares. It shows with the next arrange.
    func add(_ view: NSView, share: Double? = nil, after other: NSView? = nil) {
        let index = all.firstIndex { $0.view === other }.map { $0 + 1 } ?? all.count
        let mean = all.isEmpty ? 1 : all.reduce(0) { $0 + $1.share } / Double(all.count)
        all.insert(Part(view: view, share: share ?? mean), at: index)
    }

    func remove(_ view: NSView) {
        all.removeAll { $0.view === view }
        view.removeFromSuperview()
    }

    /// Puts view where old was: at its size and with the dividers where they were, unless it is folded. view can be in old, or
    /// old go into view with moving, so each goes to its place before the other leaves the window: with it, it would lose the
    /// keyboard.
    func replace(_ old: NSView, with view: NSView, isFolded: Bool, moving: () -> Void) {
        guard let part = all.firstIndex(where: { $0.view === old }) else { return }
        all[part].view = view
        let ends = arrangedSubviews.dropLast().map { isVertical ? $0.frame.maxX : $0.frame.maxY }
        let index = isFolded ? nil : arrangedSubviews.firstIndex(of: old)
        if let index {
            view.frame = old.frame
            insertArrangedSubview(view, at: index)
        }
        moving()
        if old.superview === self { old.removeFromSuperview() }
        guard index != nil else { return }
        for (index, end) in ends.enumerated() { setPosition(end, ofDividerAt: index) }
    }

    /// Takes the parts out whose panes are all folded, and puts the others in at their places. Those that stay keep the
    /// keyboard. size gives them the length after it.
    func arrange(without folded: [TerminalView]) {
        let shown = parts.filter { !$0.isFolded(among: folded) }
        for view in arrangedSubviews where !shown.contains(view) { view.removeFromSuperview() }
        for (index, view) in shown.enumerated() where view.superview !== self { insertArrangedSubview(view, at: index) }
        for part in parts { (part as? PaneSplit)?.arrange(without: folded) }
    }

    // MARK: The shares

    /// Every part's share of the length with none folded, which add up to 1.
    var shares: [Double] {
        measure()
        let total = all.reduce(0) { $0 + $1.share }
        return all.map { total > 0 ? $0.share / total : 1 / Double(all.count) }
    }

    /// The lengths of the parts in it.
    private var lengths: [Double] { arrangedSubviews.map { Double(isVertical ? $0.frame.width : $0.frame.height) } }

    /// Reads the shares of the parts in it, and in the splits in it, from their lengths, since the user moves the dividers. The
    /// folded ones keep theirs beside those.
    func measure() {
        let shown = all.indices.filter { all[$0].view.superview === self }
        let lengths = self.lengths, total = lengths.reduce(0, +)
        let share = shown.reduce(0) { $0 + all[$1].share }
        if total > 0 {
            for (index, length) in zip(shown, lengths) { all[index].share = (share > 0 ? share : 1) * length / total }
        }
        for part in parts { (part as? PaneSplit)?.measure() }
    }

    /// Gives every part the same share, folded or not, and with inner, those of the splits in it too.
    func equalize(inner: Bool = false) {
        for index in all.indices { all[index].share = 1 }
        if inner { for part in parts { (part as? PaneSplit)?.equalize(inner: true) } }
    }

    /// Gives the parts in it the length by their shares, and then so the splits in it, as their sizes come from this one's.
    func size() {
        setShares(all.filter { $0.view.superview === self }.map(\.share))
        for view in arrangedSubviews { (view as? PaneSplit)?.size() }
    }

    /// Where each pane is with none folded, in the rectangle, where up is larger.
    func places(in rect: NSRect) -> [(pane: TerminalView, frame: NSRect)] {
        var before: CGFloat = 0
        return zip(parts, shares).flatMap { part, share -> [(pane: TerminalView, frame: NSRect)] in
            let share = CGFloat(share)
            defer { before += share }
            // As after the divider between them, so that two beside each other do not touch.
            let frame = isVertical
                ? NSRect(x: rect.minX + before * rect.width, y: rect.minY,
                         width: max(share * rect.width - dividerThickness, 0), height: rect.height)
                : NSRect(x: rect.minX, y: rect.maxY - (before + share) * rect.height,
                         width: rect.width, height: max(share * rect.height - dividerThickness, 0))
            if let split = part as? PaneSplit { return split.places(in: frame) }
            return part.terminals.map { ($0, frame) }
        }
    }

    // MARK: The dividers

    /// Drags a divider, until the button is let go. A part pulled in to almost nothing is then folded, with the share it had.
    override func mouseDown(with event: NSEvent) {
        measure()
        let before = all, shown = arrangedSubviews, start = lengths
        super.mouseDown(with: event)
        let end = lengths, least = end.reduce(0, +) * Self.foldingShare
        // Panes may have come and gone meanwhile.
        guard shown == arrangedSubviews, parts == before.map(\.view),
              let index = end.indices.first(where: { end[$0] < least && end[$0] < start[$0] }) else { return }
        all = before
        size()
        (window?.delegate as? TabbedWindow)?.fold(shown[index].terminals)
    }

    override var dividerColor: NSColor { Chrome.line }

    override func drawDivider(in rect: NSRect) {
        var line = rect
        if isVertical, let window {
            // The part of the window that no toolbar covers.
            line = rect.intersection(convert(window.contentLayoutRect, from: nil)).insetBy(dx: 0, dy: Self.lineInset)
        }
        guard !line.isEmpty else { return }
        dividerColor.setFill()
        line.fill()
    }
}
