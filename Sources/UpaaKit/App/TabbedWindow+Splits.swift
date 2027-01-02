import AppKit

/// The splits of a tab: making, moving through, zooming and resizing panes.
extension TabbedWindow {
    /// Puts a new pane to the right of the focused one.
    @objc func splitRight(_ sender: Any?) {
        attempt(StartFailure.split) { try split(tabs[selected].focus, vertical: true) }
    }

    /// Puts a new pane below the focused one.
    @objc func splitDown(_ sender: Any?) {
        attempt(StartFailure.split) { try split(tabs[selected].focus, vertical: false) }
    }

    @objc func showNextPane(_ sender: Any?) {
        movePane(by: 1)
    }

    @objc func showPreviousPane(_ sender: Any?) {
        movePane(by: -1)
    }

    /// Window > Show Pane Above, Below, Left and Right (Cmd-Option-arrows, #266), past the edge in the item's tag.
    @objc func showPane(_ sender: NSMenuItem) {
        guard let edge = NSRectEdge(rawValue: UInt(sender.tag)), let pane = pane(toward: edge) else { return NSSound.beep() }
        show(pane)
    }

    /// Window > Zoom Pane (Shift-Cmd-Return, as in Ghostty): the focused pane fills the tab, or the tab shows its panes
    /// again. As in Ghostty, moving to another pane, a new split and the zoomed pane closing show them again too.
    @objc func toggleZoom(_ sender: Any?) {
        let tab = tabs[selected]
        if tab.zoom != nil {
            unzoom(tab)
        } else if tab.open.count > 1 {
            let slot = ZoomSlot(tab.focus)
            replace(tab.focus, with: slot, in: tab)
            tab.zoom = slot
            show(tab)
        } else {
            return NSSound.beep()
        }
        window.makeFirstResponder(tab.focus)
        refresh()
    }

    /// Puts the zoomed pane back in its place among the tab's panes, and shows them.
    func unzoom(_ tab: Tab) {
        guard let slot = tab.zoom else { return }
        tab.zoom = nil
        // First, so that the pane, which may have the keyboard, does not move under a hidden view.
        tab.top.isHidden = false
        replace(slot, with: slot.pane, in: tab)
    }

    /// Window > Resize Pane > Move Divider (Control-Cmd-arrows, as in Ghostty): moves the divider beside the focused pane
    /// toward the edge in the item's tag, keeping each pane beside it at least smallestPaneShare of the split view.
    @objc func resizePane(_ sender: NSMenuItem) {
        guard let edge = NSRectEdge(rawValue: UInt(sender.tag)), let found = divider(toward: edge) else { return NSSound.beep() }
        let (split, index) = found
        let length = split.isVertical ? split.bounds.width : split.bounds.height
        let before = split.arrangedSubviews[index].frame
        let after = split.arrangedSubviews[index + 1].frame
        let (start, position, end) = split.isVertical ? (before.minX, before.maxX, after.maxX) : (before.minY, before.maxY, after.maxY)
        // A split view is flipped, so up is toward the smaller position, as left is.
        let step = edge == .maxY || edge == .minX ? -Self.resizeStep : Self.resizeStep
        let margin = length * Self.smallestPaneShare
        split.setPosition(min(max(position + step, start + margin), end - margin), ofDividerAt: index)
    }

    /// How far Control-Cmd-arrow moves a divider: Ghostty's default.
    private static let resizeStep: CGFloat = 10

    /// The smallest part of a split view that moving a divider leaves a pane, as Ghostty keeps a split's side.
    private static let smallestPaneShare: CGFloat = 0.1

    /// The divider that moving toward the edge moves, and its index: in the nearest split view around the focused pane
    /// that lays panes out across that edge, the one after the part with the pane, or before it for the last part. As
    /// Ghostty, whose splits hold two parts each, moves the innermost split's.
    func divider(toward edge: NSRectEdge) -> (NSSplitView, Int)? {
        let tab = tabs[selected]
        let vertical = edge == .minX || edge == .maxX
        var view: NSView = tab.focus
        while view !== tab.top, let split = view.superview as? NSSplitView {
            let parts = split.arrangedSubviews
            if split.isVertical == vertical, parts.count > 1, let index = parts.firstIndex(of: view) {
                return (split, min(index, parts.count - 2))
            }
            view = split
        }
        return nil
    }

    /// Window > Resize Pane > Make Panes Equal (Control-Cmd-=, as in Ghostty): gives the panes of every split view in the
    /// selected tab the same size.
    @objc func equalizePanes(_ sender: Any?) {
        let split = tabs[selected].top as? PaneSplit
        split?.equalize(inner: true)
        split?.size()
    }

    /// Puts a new pane to the right of the pane (or below it), in the given directory or else the pane's, selecting its tab
    /// first, and returns the new pane. A folded one (#815) gets the size it has when opened, and leaves the tab, the keyboard
    /// and the other panes as they are. Throws a StartFailure.
    func split(_ pane: TerminalView, vertical: Bool, in directory: String? = nil, folded: Bool = false) throws -> TerminalView {
        guard let index = tabs.firstIndex(where: { $0.panes.contains(pane) }) else { throw StartFailure.other }
        let terminal = try makeTerminal(directory ?? tabs[index].directory(of: pane), [])
        let tab = tabs[index]
        if !folded {
            if index != selected { select(index) }
            unzoom(tab)
        }
        watch(terminal)
        measure(tab)
        let place = tab.place(of: pane)
        let parent: PaneSplit
        if let split = tab.split(with: place), split.isVertical == vertical {
            parent = split
            parent.add(terminal, after: place)
        } else {
            parent = PaneSplit(vertical: vertical)
            parent.add(place)
            parent.add(terminal)
            replace(place, with: parent, in: tab) { parent.arrange(without: tab.folded) }
        }
        if !folded { parent.equalize() }
        arrange(tab)
        if folded {
            layOut(tab) { fold([terminal]) }
        } else {
            window.makeFirstResponder(terminal)
        }
        return terminal
    }

    /// Puts view where old was: in old's split view (PaneSplit.replace), or as the tab's top view. A new split view has no
    /// size of its own yet, and AppKit would leave it without one (#466). moving puts old into view, if it goes there.
    func replace(_ old: NSView, with view: NSView, in tab: Tab, moving: () -> Void = {}) {
        if let split = tab.split(with: old) {
            return split.replace(old, with: view, isFolded: tab.isFolded(view), moving: moving)
        }
        tab.top = view
        view.frame = old.frame
        guard let host = old.superview else {
            view.removeFromSuperview()
            return moving()
        }
        host.addSubview(view)
        moving()
        show(tab)
    }

    private func movePane(by step: Int) {
        let tab = tabs[selected]
        let panes = tab.panes
        guard let index = panes.firstIndex(of: tab.focus), panes.count > 1 else { return }
        show(panes[(index + step + panes.count) % panes.count])
    }

    /// The nearest pane past the focused one's edge (in window coordinates, where up is maxY) that lies beside it across
    /// that edge. A zoomed or folded pane is where it was among the others.
    func pane(toward edge: NSRectEdge) -> TerminalView? {
        let tab = tabs[selected]
        let from = tab.frame(of: tab.focus)
        // How far past the edge a pane starts, or nil when it is not past the edge or not beside the focused pane.
        func distance(to frame: NSRect) -> CGFloat? {
            let acrossX = frame.minX < from.maxX && frame.maxX > from.minX
            let acrossY = frame.minY < from.maxY && frame.maxY > from.minY
            switch edge {
            case .minX: return frame.maxX <= from.minX && acrossY ? from.minX - frame.maxX : nil
            case .maxX: return frame.minX >= from.maxX && acrossY ? frame.minX - from.maxX : nil
            case .minY: return frame.maxY <= from.minY && acrossX ? from.minY - frame.maxY : nil
            case .maxY: return frame.minY >= from.maxY && acrossX ? frame.minY - from.maxY : nil
            @unknown default: return nil
            }
        }
        return tab.places
            .compactMap { place in distance(to: place.frame).map { (place.pane, $0) } }
            .min { $0.1 < $1.1 }?.0
    }
}
