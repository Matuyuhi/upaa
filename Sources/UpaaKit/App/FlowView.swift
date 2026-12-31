import AppKit

/// Lays views out left to right in rows, wrapping at its own width, and is as high as its rows. In a scroll view it has
/// only the views in sight and as far again above and below, and makes others as they come near: a commit or a folder can
/// have thousands, which held the window for seconds (#779). VoiceOver has them all.
final class FlowView: NSView {
    private let spacing: CGFloat = 4
    private let sizes: [NSSize]
    /// Makes the view at an index of sizes.
    private let make: (Int) -> NSView
    private let isVoiceOverOn: () -> Bool
    private var voiceOverChange: NSKeyValueObservation?
    /// Where each view goes at the width now.
    private var places: [NSRect] = []
    private var made: [Int: NSView] = [:]

    init(sizes: [NSSize], isVoiceOverOn: @escaping () -> Bool, make: @escaping (Int) -> NSView) {
        self.sizes = sizes
        self.isVoiceOverOn = isVoiceOverOn
        self.make = make
        super.init(frame: .zero)
        arrange()
        voiceOverChange = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            DispatchQueue.main.async { self?.needsLayout = true }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: places.map(\.maxY).max() ?? 0)
    }

    override func setFrameSize(_ size: NSSize) {
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        guard widthChanged else { return }
        arrange()
        invalidateIntrinsicContentSize()
        needsLayout = true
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

    private func arrange() {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        places = sizes.map { size in
            if x > 0, x + size.width > bounds.width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            defer {
                x += size.width + spacing
                rowHeight = max(rowHeight, size.height)
            }
            return NSRect(x: x, y: y, width: min(size.width, bounds.width), height: size.height)
        }
    }

    /// Goes by the scroll view's part and not by visibleRect, which is empty while the panel is closed.
    override func layout() {
        super.layout()
        let scroll = isVoiceOverOn() ? nil : enclosingScrollView
        let part = scroll.map { convert($0.contentView.bounds, from: $0.contentView) } ?? bounds
        let near = part.insetBy(dx: 0, dy: -part.height)
        for (index, place) in places.enumerated() {
            guard place.intersects(near) else {
                made.removeValue(forKey: index)?.removeFromSuperview()
                continue
            }
            if made[index] == nil {
                let view = make(index)
                made[index] = view
                addSubview(view)
            }
            made[index]?.frame = place
        }
    }
}
