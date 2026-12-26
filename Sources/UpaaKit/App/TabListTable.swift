import AppKit

/// The tab list's table, which moves a row held down and dragged among the others as the pointer goes: the held row
/// lifts and follows the pointer up and down, among the places it can take, the table animates the others out of its way
/// where its middle is, and it settles into the place left for it, as a tab along the top does (#46). AppKit's own row
/// dragging is not used: its picture of the row jumped away from the pointer as the drag started.
final class TabListTable: NSTableView {
    /// A row was pressed, and let go of on it without a drag.
    var onPress: ((Int) -> Void)?
    var onClick: (() -> Void)?
    /// The places that the pressed row can go to, each as the rows that are there now, its own included; none for a row
    /// that stays where it is, or when another is in its place by now.
    var places: ((Int) -> [Range<Int>])?
    /// A held row starts to be dragged. The rows after it may go.
    var onLift: ((Int) -> Void)?
    /// The held row has moved to another place; the table and its rows are to follow.
    var onMove: ((_ from: Int, _ to: Int) -> Void)?
    /// A row that was dragged has settled, so many places from where it was, or in the same one.
    var onMoved: ((_ row: Int, _ by: Int) -> Void)?
    /// The row held down: where it is, how many places it has moved, and the pointer's height in the window when it was
    /// pressed.
    private var held: (row: Int, moved: Int, start: CGFloat)?
    /// The held row's picture over the list, from the drag's start until it has settled: the row it stands for, hidden
    /// meanwhile, and how far above the picture's bottom the pointer holds it.
    private var lifted: (view: NSView, row: TabListPillRow, grab: CGFloat)?
    var dragging: Bool { lifted != nil }

    /// The lifted row's pill, opaque so that the rows it passes over do not show through it, and its shadow.
    private static let liftedColor = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 66 / 255, green: 66 / 255, blue: 74 / 255, alpha: 1)
            : NSColor(srgbRed: 250 / 255, green: 250 / 255, blue: 252 / 255, alpha: 1)
    }
    private static let liftedShadow = (y: CGFloat(-3), blur: CGFloat(8), alpha: CGFloat(0.25))
    /// How near the middle of another place counts as there, since the picture stops exactly at the first and last ones.
    private static let reach: CGFloat = 1

    override func mouseDown(with event: NSEvent) {
        // A press while the last row dragged still settles is not taken.
        if lifted != nil { say("#717 press while one settles") }
        guard lifted == nil else { return }
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return super.mouseDown(with: event) }
        held = (row, 0, event.locationInWindow.y)
        watch(event)
        onPress?(row)
    }

    private var watching = false
    private weak var pressedOn: NSView?
    private func watch(_ event: NSEvent) {
        pressedOn = window?.contentView?.superview?.hitTest(event.locationInWindow)
        say("#717 press at \(event.locationInWindow.y) on \(pressedOn.map { "\($0)" } ?? "nothing")")
        guard !watching else { return }
        watching = true
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let late = String(format: "%.3f", ProcessInfo.processInfo.systemUptime - event.timestamp)
            let view = self?.pressedOn
            say("#717 app got \(event.type.rawValue) at \(event.locationInWindow.y), \(late) s late, window \(event.windowNumber) of \(self?.window?.windowNumber ?? 0), active \(NSApp.isActive), pressed view there \(view != nil) in window \(view?.window != nil)")
            return event
        }
    }

    override func mouseDragged(with event: NSEvent) {
        say("#717 table got a move at \(event.locationInWindow.y)")
        guard let hold = held, lifted != nil || abs(event.locationInWindow.y - hold.start) > Chrome.dragDistance,
              places?(hold.row).isEmpty == false else { return }
        if lifted == nil {
            say("#717 lift \(abs(event.locationInWindow.y - hold.start)) points away, \(ProcessInfo.processInfo.systemUptime - event.timestamp) s late")
            onLift?(hold.row)
            lift(hold.row, from: hold.start)
        }
        follow(event.locationInWindow)
    }

    /// The list scrolled under the picture, so the picture's place among the rows is found again (#331).
    @objc private func scrolled() {
        if let window { follow(window.mouseLocationOutsideOfEventStream) }
    }

    /// The picture goes to the pointer, a point in the window, and the other rows make room for it there.
    private func follow(_ point: NSPoint) {
        guard let hold = held, let lifted, let host = lifted.view.superview, let scroll = enclosingScrollView,
              let places = self.places?(hold.row), let own = places.firstIndex(where: { $0.contains(hold.row) }) else { return }
        let rects = places.map { rect(ofRow: $0.lowerBound).union(rect(ofRow: $0.upperBound - 1)) }
        // The picture stays in the list: among the places it can take, and in what of them shows.
        let list = host.convert(rects[0].union(rects[rects.count - 1]), from: self).intersection(scroll.frame)
            .insetBy(dx: 0, dy: TabList.rowGap / 2)
        guard !list.isNull else { return }
        let y = host.convert(point, from: nil).y - lifted.grab
        lifted.view.frame.origin.y = min(max(list.minY, y), list.maxY - lifted.view.frame.height)
        // The others make room where the picture's middle is, as the tabs along the top do.
        let place = Self.place(of: own, at: convert(lifted.view.frame, from: host).midY, among: rects.map(\.midY))
        guard place != own else { return }
        let to = place > own ? places[place].upperBound - 1 : places[place].lowerBound
        held = (to, hold.moved + place - own, hold.start)
        // The table's own row animation is longer, and lagged behind the pointer; this is the one the tabs along the
        // top slide with.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            onMove?(hold.row, to)
        }
    }

    /// The place that what was at own goes to with its middle at the height, among the middles of all the places.
    static func place(of own: Int, at middle: CGFloat, among middles: [CGFloat]) -> Int {
        middles.enumerated().filter { $0 != own && $1 < middle + ($0 < own ? -reach : reach) }.count
    }

    /// Lifts the row over the list: its picture on an opaque pill with a shadow, and the row itself hidden. The
    /// picture goes in the view around the list, where the list's clipping does not cut its shadow. The pointer holds it at
    /// the height in the window where the row was pressed: by the first move it can be far from there, since AppKit gives
    /// the moves that came while upaa was busy as one (#717).
    private func lift(_ row: Int, from start: CGFloat) {
        guard let rowView = rowView(atRow: row, makeIfNecessary: false) as? TabListPillRow,
              let host = enclosingScrollView?.superview else { return }
        let shape = rowView.pill(in: rowView.bounds)
        guard let picture = rowView.bitmapImageRepForCachingDisplay(in: shape) else { return }
        rowView.cacheDisplay(in: shape, to: picture)
        let image = NSImage(size: shape.size)
        image.addRepresentation(picture)
        let pill = Fill(Self.liftedColor, cornerRadius: TabListPillRow.radius)
        pill.edge = Chrome.line
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: Self.liftedShadow.y)
        shadow.shadowBlurRadius = Self.liftedShadow.blur
        shadow.shadowColor = NSColor(white: 0, alpha: Self.liftedShadow.alpha)
        pill.shadow = shadow
        pill.frame = host.convert(shape, from: rowView)
        let name = NSImageView(image: image)
        name.frame = pill.bounds
        pill.addSubview(name)
        host.addSubview(pill)
        rowView.alphaValue = 0
        lifted = (pill, rowView, host.convert(NSPoint(x: 0, y: start), from: nil).y - pill.frame.minY)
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
        say("#717 release, moved \(hold.moved), lifted \(lifted != nil)")
        held = nil
        guard let lifted, let host = lifted.view.superview else {
            // Letting go on another row takes the press back, as a button does.
            if row(at: convert(event.locationInWindow, from: nil)) == hold.row { onClick?() }
            return
        }
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        let place = host.convert(lifted.row.pill(in: rect(ofRow: hold.row)), from: self)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            lifted.view.animator().frame = place
        }) { [weak self] in
            lifted.view.removeFromSuperview()
            lifted.row.alphaValue = 1
            self?.lifted = nil
            say("#717 settled by \(hold.moved)")
            self?.onMoved?(hold.row, hold.moved)
        }
    }
}

private func say(_ text: String) { fputs(text + String(format: " @%.3f\n", ProcessInfo.processInfo.systemUptime), stderr) }
