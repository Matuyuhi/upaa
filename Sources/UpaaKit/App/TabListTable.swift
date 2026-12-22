import AppKit

/// The tab list's table, which moves a row held down and dragged among the others as the pointer goes: the held row
/// lifts and follows the pointer up and down, inside the list, the table animates the others out of its way where its
/// middle is, and it settles into the place left for it, as a tab along the top does (#46). A click selects the row at
/// once, as the table's own does. AppKit's own row dragging is not used: its picture of the row jumped away from the
/// pointer as the drag started.
final class TabListTable: NSTableView {
    /// The held row has moved to another place; the table and its rows are to follow.
    var onMove: ((_ from: Int, _ to: Int) -> Void)?
    /// A row that was dragged has settled, in the same place or another.
    var onMoved: ((_ from: Int, _ to: Int) -> Void)?
    /// The row held down: where it was and is, and the pointer's height in the window when it was pressed.
    private var held: (from: Int, row: Int, start: CGFloat)?
    /// The held row's picture over the list, from the drag's start until it has settled: the row it stands for, hidden
    /// meanwhile, and how far above the picture's bottom the pointer holds it.
    private var lifted: (view: NSView, row: NSTableRowView, grab: CGFloat)?
    var dragging: Bool { lifted != nil }

    /// The lifted row's pill, opaque so that the rows it passes over do not show through it, and its shadow.
    private static let liftedColor = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 66 / 255, green: 66 / 255, blue: 74 / 255, alpha: 1)
            : NSColor(srgbRed: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 1)
    }
    private static let liftedShadow = (y: CGFloat(-3), blur: CGFloat(8), alpha: CGFloat(0.25))

    override func mouseDown(with event: NSEvent) {
        // A press while the last row dragged still settles is not taken.
        guard lifted == nil else { return }
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return super.mouseDown(with: event) }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        held = (row, row, event.locationInWindow.y)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let hold = held, lifted != nil || abs(event.locationInWindow.y - hold.start) > Chrome.dragDistance else { return }
        if lifted == nil { lift(hold.row, at: event.locationInWindow) }
        follow(event.locationInWindow)
    }

    /// The list scrolled under the picture, so the picture's place among the rows is found again (#331).
    @objc private func scrolled() {
        if let window { follow(window.mouseLocationOutsideOfEventStream) }
    }

    /// The picture goes to the pointer, a point in the window, and the other rows make room for it there.
    private func follow(_ point: NSPoint) {
        guard let hold = held, let lifted, let host = lifted.view.superview, let scroll = enclosingScrollView else { return }
        // The picture stays in the list: among the rows, and in what of them shows.
        let list = host.convert(bounds, from: self).intersection(scroll.frame).insetBy(dx: 0, dy: TabList.rowGap / 2)
        let y = host.convert(point, from: nil).y - lifted.grab
        lifted.view.frame.origin.y = min(max(list.minY, y), list.maxY - lifted.view.frame.height)
        // The others make room where the picture's middle is, as the tabs along the top do.
        let middle = convert(lifted.view.frame, from: host).midY
        let place = (0..<numberOfRows).filter { $0 != hold.row && rect(ofRow: $0).midY < middle }.count
        guard place != hold.row else { return }
        held?.row = place
        // The table's own row animation is longer, and lagged behind the pointer; this is the one the tabs along the
        // top slide with.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            onMove?(hold.row, place)
        }
    }

    /// Lifts the row over the list: its picture on an opaque pill with a shadow, and the row itself hidden. The
    /// picture goes in the view around the list, where the list's clipping does not cut its shadow.
    private func lift(_ row: Int, at point: NSPoint) {
        guard let rowView = rowView(atRow: row, makeIfNecessary: false), let host = enclosingScrollView?.superview,
              let picture = rowView.bitmapImageRepForCachingDisplay(in: rowView.bounds) else { return }
        rowView.cacheDisplay(in: rowView.bounds, to: picture)
        let image = NSImage(size: rowView.bounds.size)
        image.addRepresentation(picture)
        let pill = Fill(Self.liftedColor, cornerRadius: TabListPillRow.radius)
        pill.edge = Chrome.line
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: Self.liftedShadow.y)
        shadow.shadowBlurRadius = Self.liftedShadow.blur
        shadow.shadowColor = NSColor(white: 0, alpha: Self.liftedShadow.alpha)
        pill.shadow = shadow
        // The row's view takes the space between rows too; the pill does not.
        pill.frame = host.convert(rowView.frame.insetBy(dx: 0, dy: TabList.rowGap / 2), from: self)
        let name = NSImageView(image: image)
        name.frame = pill.bounds.insetBy(dx: 0, dy: -TabList.rowGap / 2)
        pill.addSubview(name)
        host.addSubview(pill)
        rowView.alphaValue = 0
        lifted = (pill, rowView, host.convert(point, from: nil).y - pill.frame.minY)
        // Two fingers scroll the list while the row is held too.
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification,
                                                   object: clip)
        }
    }

    /// The picture slides into the place the rows left for it, and the row shows again in its stead.
    override func mouseUp(with event: NSEvent) {
        guard let hold = held else { return super.mouseUp(with: event) }
        held = nil
        guard let lifted, let host = lifted.view.superview else { return }
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        let place = host.convert(rect(ofRow: hold.row).insetBy(dx: 0, dy: TabList.rowGap / 2), from: self)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            lifted.view.animator().frame = place
        }) { [weak self] in
            lifted.view.removeFromSuperview()
            lifted.row.alphaValue = 1
            self?.lifted = nil
            self?.onMoved?(hold.from, hold.row)
        }
    }
}
