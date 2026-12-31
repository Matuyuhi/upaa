import AppKit

/// The tabs along the top, in the toolbar while the tab list is hidden (design A3). A tab shows its name, a dot before
/// it while the tab has output not seen yet (orange while its Claude Code waits for the user, #233; an orange bell for a
/// bell not seen yet, #270), its colors (#302), and a close button while the pointer is on it; dragging a tab moves it
/// among the others, and the middle button closes it. A tab that opens widens from nothing and one that closes narrows
/// to nothing, and when they do not all fit, they narrow as far as their names can still be read and then scroll
/// sideways, with two fingers or the wheel, fading at the ends they go past; the selected tab is brought into view
/// (#293) and kept there when the room changes, unless the tabs were scrolled away from it by hand (#330), and a tab
/// dragged to an end brings the tabs past that end to it (#329). With the tabs grouped by project (#489), a thin line
/// sets each project's apart from the one's before, and a tab is dragged within its project. VoiceOver reads each tab as a
/// tab with its name, whether it is selected, what its dot means and whether it opens soon, in the order they are shown,
/// and selects it with a press (#175).
final class TabStrip: NSView {
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    /// A tab was dragged past so many others, to the left when negative.
    var onMove: ((_ tab: UUID, _ by: Int) -> Void)?
    /// Fills a tab's menu (a right click).
    var onMenu: ((Int, NSMenu) -> Void)?
    /// The widest the strip may be, from what the toolbar's buttons leave, which the window sets before the first tab
    /// is shown.
    var room: CGFloat = 0 {
        didSet {
            guard room != oldValue else { return }
            // The selected tab stays in view if most of it was; tabs scrolled away from it by hand stay there (#330).
            if let selected = tabs.first(where: { $0.isSelected }), 0...bounds.width ~= selected.frame.midX {
                reveal = selected
            }
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    /// In order, with the closing ones still in their places until they have narrowed.
    private var tabs: [TabStripTab] = []
    /// The tip of the tabs' close buttons.
    var closeTip = "" {
        didSet { tabs.forEach { $0.close.toolTip = closeTip } }
    }
    private var animation: Timer?
    /// The tab held down: where it was as it began to move, where the pointer took it, and whether it has moved yet.
    private var held: (tab: TabStripTab, from: Int, start: CGFloat, offset: CGFloat, moved: Bool)?
    /// What the owner showed while a tab was being dragged, shown once the drag ends.
    private var pending: (items: [Item], selected: Int)?
    /// How far the tabs are moved to the left, while they do not all fit.
    private var scroll: CGFloat = 0
    /// The tab to bring into view at the next layout: the one just selected, until the tabs have stopped widening.
    private weak var reveal: TabStripTab?
    /// The lines between the projects.
    private var dividers: [Fill] = []
    /// Fades the ends the tabs are scrolled past.
    private let ends = CAGradientLayer()
    /// Scrolls the tabs while one is dragged and kept at an end.
    private var edging: Timer?

    private static let height: CGFloat = 28
    private static let gap: CGFloat = 2
    /// Between two projects' tabs: the space in the gap's place, and the line in its middle.
    private static let divider = (gap: CGFloat(11), width: CGFloat(1), height: CGFloat(14))
    /// Before the tabs widen from nothing: AppKit logs a warning for an item it measures with no width (#516).
    private static let leastWidth: CGFloat = 1
    private static let widest: CGFloat = 200
    /// A tab narrows no further than this, where about four letters of its name still show; a shorter name's tab keeps
    /// its own width.
    private static let narrowest = 2 * TabStripTab.nameInset + TabStripTab.shortestName
    /// How far from an end the tabs fade, once they are scrolled this far past it.
    private static let fade: CGFloat = 16
    /// How far one step of a wheel that turns in steps moves the tabs.
    private static let wheelStep: CGFloat = 10
    /// How fast the tabs scroll under a tab dragged to an end, in points a second.
    private static let dragScrollSpeed: CGFloat = 240

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        ends.startPoint = CGPoint(x: 0, y: 0.5)
        ends.endPoint = CGPoint(x: 1, y: 0.5)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// `dot` is what the tab's dot means, as the tab list says it, or nil for no dot; `progress` how far along a program
    /// in the tab says it is, a line under the name (#314); `project` the one it is grouped under, nil for all without
    /// groups.
    typealias Item = (id: UUID, title: String, dot: String?, waiting: Bool, bell: Bool, colors: TabColors,
                      progress: TerminalSession.Progress?, opening: Bool, project: Project?)

    /// The tabs by their id, so that one that opens, closes or moves is told from the others. While a
    /// tab is being dragged, the tabs stay as the drag left them, and the last ones shown come once it ends.
    func show(_ items: [Item], selected: Int) {
        guard held?.moved != true else { return pending = (items, selected) }
        pending = nil
        let ids = items.map(\.id)
        for tab in tabs where !ids.contains(tab.id) { tab.target = 0 }
        var order: [TabStripTab] = items.enumerated().map { index, item in
            let tab = tabs.first { $0.id == item.id && $0.target == 1 } ?? newTab(item.id)
            tab.title = item.title
            tab.dot = item.dot
            tab.waiting = item.waiting
            tab.bell = item.bell
            tab.colors = item.colors
            tab.opening = item.opening
            tab.project = item.project
            tab.progress.progress = item.progress
            if index == selected, !tab.isSelected { reveal = tab }
            tab.isSelected = index == selected
            return tab
        }
        for (index, tab) in tabs.enumerated() where tab.target == 0 {
            let before = tabs[..<index].last { order.contains($0) }
            order.insert(tab, at: before.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        let moved = tabs != order
        tabs = order
        animate()
        // With no width on its way, the tabs slide to their new order, and to where the selected one is in view.
        if moved || reveal != nil, animation == nil { slide() }
    }

    /// Coming into the toolbar, the tabs widen from nothing.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        tabs.forEach { $0.shown = 0 }
        reveal = tabs.first { $0.isSelected }
        animate()
    }

    private func newTab(_ id: UUID) -> TabStripTab {
        let tab = TabStripTab(id: id)
        tab.close.toolTip = closeTip
        tab.onSelect = { [weak self, weak tab] in
            if let self, let tab, let index = self.open.firstIndex(of: tab) { self.onSelect?(index) }
        }
        tab.onClose = { [weak self, weak tab] in
            if let self, let tab, let index = self.open.firstIndex(of: tab) { self.onClose?(index) }
        }
        addSubview(tab)
        return tab
    }

    /// The tabs that are not closing, which are the owner's tabs in the owner's order.
    private var open: [TabStripTab] { tabs.filter { $0.target == 1 } }

    /// Moves each tab's width toward where it is going, over Chrome.animation; without a window, at once.
    private func animate() {
        guard window != nil else {
            tabs.forEach { $0.shown = $0.target }
            return settle()
        }
        guard animation == nil else { return }
        guard tabs.contains(where: { $0.shown != $0.target }) else { return settle() }
        var last = CACurrentMediaTime()
        let timer = Timer(timeInterval: Chrome.frameInterval, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let now = CACurrentMediaTime()
            let step = CGFloat((now - last) / Chrome.animation)
            last = now
            for tab in self.tabs {
                tab.shown = tab.target > tab.shown ? min(tab.target, tab.shown + step) : max(tab.target, tab.shown - step)
            }
            if self.tabs.allSatisfy({ $0.shown == $0.target }) {
                timer.invalidate()
                self.animation = nil
            }
            self.settle()
        }
        RunLoop.main.add(timer, forMode: .common)
        animation = timer
    }

    /// Lets the closed tabs go, and sizes and lays out the rest.
    private func settle() {
        tabs.removeAll { tab in
            guard tab.target == 0, tab.shown == 0 else { return false }
            tab.removeFromSuperview()
            return true
        }
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    /// Each tab's width: its name's, eased in or out while it opens or closes. To fit the room, each gives up the same
    /// share of what it has above the narrowest; with nothing left to give up, the tabs are wider than the room, and
    /// scroll.
    private func widths() -> [CGFloat] {
        let natural = tabs.map { min(Self.widest, $0.naturalWidth) * ease($0.shown) }
        let spare = zip(natural, tabs).map { max(0, $0 - Self.narrowest * ease($1.shown)) }
        let over = natural.reduce(0, +) + gaps - room
        let share = over > 0 ? min(1, over / max(1, spare.reduce(0, +))) : 0
        return zip(natural, spare).map { $0 - $1 * share }
    }

    /// The space before the tab at the index.
    private func gap(before index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        return (startsProject(index) ? Self.divider.gap : Self.gap) * ease(tabs[index].shown)
    }

    private func startsProject(_ index: Int) -> Bool { index > 0 && tabs[index].project != tabs[index - 1].project }

    private var gaps: CGFloat { tabs.indices.map(gap(before:)).reduce(0, +) }

    /// The tabs' width side by side, which is more than the room while they scroll.
    private var content: CGFloat { widths().reduce(0, +) + gaps }

    private func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }

    override var intrinsicContentSize: NSSize {
        NSSize(width: min(room, max(Self.leastWidth, content)), height: Self.height)
    }

    override func layout() {
        super.layout()
        let widths = self.widths()
        var starts: [CGFloat] = []
        var x: CGFloat = 0
        for (index, width) in widths.enumerated() {
            x += gap(before: index)
            starts.append(x)
            x += width
        }
        // The tab to show comes clear of the fade at either end.
        if let reveal, let index = tabs.firstIndex(of: reveal) {
            scroll = min(starts[index] - Self.fade, max(scroll, starts[index] + widths[index] + Self.fade - bounds.width))
            if animation == nil { self.reveal = nil }
        }
        let most = max(0, x - bounds.width)
        scroll = min(max(0, scroll), most)
        for (index, tab) in tabs.enumerated() {
            if tab !== held?.tab || held?.moved != true {
                tab.frame = NSRect(x: starts[index] - scroll, y: (bounds.height - Self.height) / 2, width: widths[index],
                                   height: Self.height)
            }
            tab.alphaValue = ease(tab.shown)
        }
        let lines = tabs.indices.filter(startsProject).map { index in
            NSRect(x: starts[index] - scroll - (gap(before: index) + Self.divider.width) / 2,
                   y: (bounds.height - Self.divider.height) / 2, width: Self.divider.width, height: Self.divider.height)
        }
        while dividers.count > lines.count { dividers.removeLast().removeFromSuperview() }
        for (index, line) in lines.enumerated() {
            if index == dividers.count {
                // In its place before it is in the strip, so that it does not slide there from the strip's corner.
                dividers.append(Fill(.tertiaryLabelColor))
                dividers[index].frame = line
                addSubview(dividers[index])
            }
            dividers[index].frame = line
        }
        // An end fades in over the first points the tabs are scrolled past it, not at once.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.mask = ends
        ends.frame = bounds
        let edge = min(0.5, Self.fade / max(1, bounds.width))
        ends.locations = [0, edge, 1 - edge, 1].map { NSNumber(value: Double($0)) }
        ends.colors = [scroll, 0, 0, most - scroll].map { CGColor(gray: 0, alpha: 1 - min(1, $0 / Self.fade)) }
        CATransaction.commit()
    }

    /// Two fingers or the wheel move the tabs sideways while they do not all fit; a wheel that turns only up and down
    /// moves them too, as it does Safari's tabs. A tab held meanwhile stays at the pointer, among the tabs now there.
    override func scrollWheel(with event: NSEvent) {
        guard content > bounds.width else { return super.scrollWheel(with: event) }
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        reveal = nil
        scroll -= delta * (event.hasPreciseScrollingDeltas ? 1 : Self.wheelStep)
        needsLayout = true
        guard let hold = held, hold.moved else { return }
        layoutSubtreeIfNeeded()
        place(hold.tab)
    }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .tabGroup }

    /// In the order shown, which a drag changes but the subviews' order does not.
    override func accessibilityChildren() -> [Any]? { open }

    // MARK: The pointer

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func pointer(_ event: NSEvent) -> CGFloat { convert(event.locationInWindow, from: nil).x }

    override func mouseDown(with event: NSEvent) {
        let x = pointer(event)
        guard let tab = open.first(where: { $0.frame.minX...$0.frame.maxX ~= x }) else { return }
        held = (tab, 0, x, x - tab.frame.minX, false)
    }

    /// The held tab follows the pointer, and the others make room for it where its middle is.
    override func mouseDragged(with event: NSEvent) {
        guard var hold = held else { return }
        let x = pointer(event)
        guard hold.moved || abs(x - hold.start) > Chrome.dragDistance else { return }
        // The tabs can change places until then.
        if !hold.moved, let from = open.firstIndex(of: hold.tab) { hold.from = from }
        hold.moved = true
        held = hold
        hold.tab.frame.origin.x = min(max(0, x - hold.offset), bounds.width - hold.tab.frame.width)
        place(hold.tab)
        if edging == nil { edge() }
    }

    /// Puts the held tab among the others of its project where its middle is.
    private func place(_ tab: TabStripTab) {
        let others = open.filter { $0 !== tab }
        let before = open.prefix { $0.project != tab.project }.count
        let place = before + others.filter { $0.project == tab.project && $0.frame.midX < tab.frame.midX }.count
        guard place != open.firstIndex(of: tab) else { return }
        tabs.removeAll { $0 === tab }
        tabs.insert(tab, at: place < others.count ? tabs.firstIndex(of: others[place])! : tabs.count)
        slide()
    }

    /// Until the drag ends: while the held tab is kept at an end, the tabs scroll toward it as far as there are more
    /// past that end, so that it can be taken to any place among them (#329).
    private func edge() {
        var last = CACurrentMediaTime()
        let timer = Timer(timeInterval: Chrome.frameInterval, repeats: true) { [weak self] timer in
            guard let self, let tab = self.held?.tab else { return timer.invalidate() }
            let now = CACurrentMediaTime()
            let step = TabStrip.dragScrollSpeed * CGFloat(now - last)
            last = now
            let toward: CGFloat = tab.frame.minX <= 0 ? -1 : tab.frame.minX >= self.bounds.width - tab.frame.width ? 1 : 0
            let before = self.scroll
            self.scroll = min(max(0, before + toward * step), max(0, self.content - self.bounds.width))
            guard self.scroll != before else { return }
            self.needsLayout = true
            self.layoutSubtreeIfNeeded()
            self.place(tab)
        }
        RunLoop.main.add(timer, forMode: .common)
        edging = timer
    }

    override func mouseUp(with event: NSEvent) {
        guard let hold = held else { return }
        held = nil
        edging?.invalidate()
        edging = nil
        guard hold.moved else {
            if let index = open.firstIndex(of: hold.tab) { onSelect?(index) }
            return
        }
        slide()
        if let to = open.firstIndex(of: hold.tab), to != hold.from { onMove?(hold.tab.id, to - hold.from) }
        if let pending { show(pending.items, selected: pending.selected) }
    }

    override func otherMouseUp(with event: NSEvent) {
        let x = pointer(event)
        if let index = open.firstIndex(where: { $0.frame.minX...$0.frame.maxX ~= x }) { onClose?(index) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let x = pointer(event)
        guard let index = open.firstIndex(where: { $0.frame.minX...$0.frame.maxX ~= x }) else { return nil }
        let menu = NSMenu()
        onMenu?(index, menu)
        return menu
    }

    /// Moves the tabs to their places as AppKit animates a view's frame.
    private func slide() {
        needsLayout = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            context.allowsImplicitAnimation = true
            layoutSubtreeIfNeeded()
        }
    }
}
