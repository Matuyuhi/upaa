import AppKit

/// A thin capsule, filled from the left as far as a limit is used.
final class UsageBar: NSView {
    private let used: CGFloat
    private let color: NSColor
    private static let height: CGFloat = 4

    init(used: Double, color: NSColor) {
        self.used = CGFloat(used)
        self.color = color
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.height) }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        guard used > 0 else { return }
        // At least as wide as it is high, so that a little use is still a round end.
        var filled = bounds
        filled.size.width = max(bounds.height, bounds.width * used)
        color.setFill()
        NSBezierPath(roundedRect: filled, xRadius: radius, yRadius: radius).fill()
    }
}
