import AppKit

/// Where a pane's view is in its scrollback, as the Mac's own scroller along the pane's right edge (#315): shown while
/// scrolling and fading afterwards, wider under the pointer, and dragged to scroll. It is a scroll view as wide as a
/// scroller, over the terminal, with an empty document as tall as the scrollback, so the scroller is AppKit's in every
/// respect but its style. A full-screen program has no scrollback, so nothing shows.
final class TerminalScroller: NSScrollView {
    /// The scroller was dragged, or its track clicked, to put this row of the scrollback at the top of the view.
    var onScroll: ((_ row: Int) -> Void)?
    /// What the scroller shows: the rows there are, the one at the top of the view, the rows in view, a row's height
    /// and the pane's.
    private var shown = (total: 0, top: 0, visible: 0, rowHeight: CGFloat(0), height: CGFloat(0))
    /// show is moving the document, which is not the user scrolling.
    private var showing = false

    /// The width of the Mac's scroller when it always shows, the widest it gets.
    static let width = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)

    /// Always the style that shows over the text while scrolling, also where System Settings > Appearance > Show scroll
    /// bars is Always or a mouse makes it so: the other style would cover the pane's last columns all the time (the
    /// owner's choice on 2026-12-13, #315). AppKit sets the style again whenever that setting changes.
    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = .overlay }
    }

    init() {
        super.init(frame: .zero)
        scrollerStyle = .overlay
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        verticalScrollElasticity = .none
        documentView = FlippedView()
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Follows the terminal: total rows to scroll through, with the row top at the top of the view and visible of them
    /// in view, each rowHeight points high.
    func show(total: Int, top: Int, visible: Int, rowHeight: CGFloat) {
        let rows = (total: total, top: top, visible: visible, rowHeight: rowHeight, height: contentSize.height)
        guard rows != shown else { return }
        shown = rows
        showing = true
        defer { showing = false }
        // The view is as tall as the rows in view and the pane's margins, so the document is taller by the rows out of
        // view.
        documentView?.frame = NSRect(
            x: 0, y: 0, width: contentSize.width, height: CGFloat(max(total - visible, 0)) * rowHeight + contentSize.height)
        // Not while a drag has it within the row already, which would pull the knob from under the pointer.
        if row != top { contentView.scroll(to: NSPoint(x: 0, y: CGFloat(top) * rowHeight)) }
        reflectScrolledClipView(contentView)
    }

    /// The row of the scrollback nearest the top of the view, as the document is scrolled.
    private var row: Int {
        shown.rowHeight > 0 ? Int((contentView.bounds.origin.y / shown.rowHeight).rounded()) : 0
    }

    /// The document moved. Not the user's scrolling while show moves it, or when the pane's height changed, which makes
    /// AppKit keep the document inside the new height: the next show puts it back where the terminal is.
    @objc private func scrolled() {
        if !showing, contentSize.height == shown.height { onScroll?(row) }
    }

    /// Only the scroller takes the mouse. Everywhere else, and while the scroller is not shown, it goes through to the
    /// terminal.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let scroller = verticalScroller, let hit = super.hitTest(point), hit.isDescendant(of: scroller) else { return nil }
        return hit
    }

    /// The wheel over the scroller scrolls the terminal, as it does on the rest of the pane.
    override func scrollWheel(with event: NSEvent) {
        superview?.scrollWheel(with: event)
    }
}
