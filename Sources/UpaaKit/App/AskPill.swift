import AppKit

/// The ground of a button that gives something to Claude Code (#491, #702), as designed: opaque over the text, with a
/// shadow.
final class AskPill: Fill {
    static let height: CGFloat = 22
    private static let radius: CGFloat = 7
    private static let symbolSize: CGFloat = 11
    private static let ground = NSColor(name: nil) { $0.isDark ? NSColor(rgb: 0x3a3a42) : .white }
    private static let softShadow = (y: CGFloat(-1), blur: CGFloat(3), alpha: CGFloat(0.2))

    init() {
        super.init(AskPill.ground, cornerRadius: AskPill.radius)
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: Self.softShadow.y)
        shadow.shadowBlurRadius = Self.softShadow.blur
        shadow.shadowColor = NSColor(white: 0, alpha: Self.softShadow.alpha)
        self.shadow = shadow
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Without its shape given, the shadow is drawn too far down and cut off there (macOS 27).
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil)
    }

    /// The bubble on such a button.
    static func bubble(_ description: String?) -> NSImage? {
        NSImage(systemSymbolName: "bubble.left", accessibilityDescription: description)?
            .withSymbolConfiguration(.init(pointSize: symbolSize, weight: .medium))
    }
}
