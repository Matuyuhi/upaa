import AppKit

/// A rounded rectangle of one color that follows light and dark mode.
class Fill: NSView {
    var color: NSColor {
        didSet { needsDisplay = true }
    }
    /// A line around the fill, as wide as the design draws lines, or none.
    var edge: NSColor? {
        didSet { needsDisplay = true }
    }

    /// Whether clicks and the pointer go to what is under it.
    var isClickedThrough = false

    init(_ color: NSColor, cornerRadius: CGFloat = 0) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isClickedThrough ? nil : super.hitTest(point) }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // Called with this view's appearance current, so the color resolves for light or dark mode.
        // A change of color fades in; the layer of a view does not animate its own changes.
        guard let layer else { return }
        let new = color.cgColor
        if let old = layer.presentation()?.backgroundColor ?? layer.backgroundColor, old != new {
            let fade = CABasicAnimation(keyPath: "backgroundColor")
            fade.fromValue = old
            fade.duration = Chrome.animation
            layer.add(fade, forKey: "color")
        }
        layer.backgroundColor = new
        layer.borderColor = edge?.cgColor
        // At least a pixel: where a point is one pixel, a thinner line shows on the right and at the bottom only.
        layer.borderWidth = edge == nil ? 0 : max(Chrome.lineWidth, 1 / (window?.backingScaleFactor ?? 1))
    }
}
