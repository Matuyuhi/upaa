import AppKit

/// Has views at places of their own, and is as high as those reach down. In a scroll view it has only the views in sight and
/// as far again above and below, and makes others as they come near: a commit can have thousands of files, a session
/// hundreds of links, and making all of them held the window (#779, #791). VoiceOver has them all.
class SightView: NSView {
    /// What the app passes for isVoiceOverOn.
    static let isVoiceOver = { NSWorkspace.shared.isVoiceOverEnabled }

    private let isVoiceOverOn: () -> Bool
    private var voiceOverChange: NSKeyValueObservation?
    /// One for each view, no two the same: a view stays while its key does.
    private var keys: [AnyHashable] = []
    /// Where each view goes at a width.
    private var arrange: (CGFloat) -> [NSRect] = { _ in [] }
    /// Makes the view at an index of keys.
    private var make: (Int) -> NSView = { _ in NSView() }
    /// Where each view goes at the width now.
    private(set) var places: [NSRect] = []
    private var made: [AnyHashable: NSView] = [:]

    init(isVoiceOverOn: @escaping () -> Bool) {
        self.isVoiceOverOn = isVoiceOverOn
        super.init(frame: .zero)
        voiceOverChange = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            DispatchQueue.main.async { self?.needsLayout = true }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show(_ keys: [AnyHashable], arrange: @escaping (CGFloat) -> [NSRect], make: @escaping (Int) -> NSView) {
        self.keys = keys
        self.arrange = arrange
        self.make = make
        arrangeAgain()
    }

    /// For another width, or when arrange goes by something that changed.
    func arrangeAgain() {
        places = arrange(bounds.width)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    /// The view at an index of the keys, nil while it is not there.
    func view(at index: Int) -> NSView? { made[keys[index]] }

    /// Places one under the other, each with its space above, and in from both sides by its inset.
    static func column(_ rows: [(top: CGFloat, inset: CGFloat, height: CGFloat)], width: CGFloat) -> [NSRect] {
        var y: CGFloat = 0
        return rows.map { row in
            y += row.top
            defer { y += row.height }
            return NSRect(x: row.inset, y: y, width: max(0, width - 2 * row.inset), height: row.height)
        }
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: places.map(\.maxY).max() ?? 0)
    }

    override func setFrameSize(_ size: NSSize) {
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        if widthChanged { arrangeAgain() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let clip = enclosingScrollView?.contentView, let document = clip.documentView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification,
                                               object: clip)
        // Rows over it that come or go move it too.
        for view in [clip, document, self] {
            view.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.frameDidChangeNotification,
                                                   object: view)
        }
    }

    @objc private func moved() { needsLayout = true }

    /// Goes by the scroll view's part and not by visibleRect, which is empty while the panel is closed.
    override func layout() {
        super.layout()
        let scroll = isVoiceOverOn() ? nil : enclosingScrollView
        let part = scroll.map { convert($0.contentView.bounds, from: $0.contentView) } ?? bounds
        let near = part.insetBy(dx: 0, dy: -part.height)
        var left = made
        made = [:]
        // From the last, each under the one after it among the subviews, as VoiceOver reads in their order, and all under
        // the views a subclass has over them.
        var order: [NSView] = []
        for index in places.indices.reversed() where places[index].intersects(near) {
            let old = left.removeValue(forKey: keys[index])
            let view = old ?? make(index)
            if old == nil {
                view.translatesAutoresizingMaskIntoConstraints = true
                addSubview(view, positioned: .below, relativeTo: order.last)
            }
            view.frame = places[index]
            made[keys[index]] = view
            order.append(view)
        }
        left.values.forEach { $0.removeFromSuperview() }
        // Some that stay changed places.
        if !zip(subviews, order.reversed()).allSatisfy({ $0 === $1 }) {
            for view in order { addSubview(view, positioned: .below, relativeTo: nil) }
        }
    }
}
