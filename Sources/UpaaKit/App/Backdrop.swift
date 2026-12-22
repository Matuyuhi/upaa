import AppKit

/// The window's ground (design A3, after Arc): a base color with three soft spots of color, for light and dark mode,
/// under a card of the terminal's default background color. The config's background-gradient is how much of the
/// spots shows through the card, and background-opacity how much of what is behind the window the whole ground covers;
/// a fully opaque ground has no spots.
/// The ground is faded as one layer under the view's subviews, so the text over it keeps its own opacity.
final class Backdrop: NSView {
    /// Where each spot is (from the top left, as fractions of the window), how far it reaches, and its colors.
    private static let spots: [(x: CGFloat, y: CGFloat, reach: CGFloat, light: UInt32, dark: UInt32)] = [
        (0.18, 0.22, 0.52, 0xa5c8ff, 0x3b5bdb),
        (0.82, 0.30, 0.46, 0xd0bfff, 0x7048e8),
        (0.60, 0.90, 0.58, 0x99e9f2, 0x0b7285),
    ]
    private static let base = (light: UInt32(0xeef1f6), dark: UInt32(0x111827))

    /// The config the ground is drawn with, read each time it is drawn.
    private let config: () -> Config
    /// Holds the base color (its own), the spots and the card.
    private let ground = CALayer()
    private let layers = Backdrop.spots.map { _ in CAGradientLayer() }
    private let card = CALayer()

    init(frame: NSRect, config: @escaping () -> Config) {
        self.config = config
        super.init(frame: frame)
        wantsLayer = true
        for spot in layers {
            spot.type = .radial
            ground.addSublayer(spot)
        }
        ground.addSublayer(card)
        layer?.addSublayer(ground)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var wantsUpdateLayer: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ([ground, card] + layers).forEach { $0.frame = bounds }
        CATransaction.commit()
    }

    override func updateLayer() {
        let config = self.config()
        let dark = effectiveAppearance.isDark
        // A change fades in, as a Fill's does; the first colors do not.
        CATransaction.begin()
        CATransaction.setDisableActions(card.backgroundColor == nil)
        CATransaction.setAnimationDuration(Chrome.animation)
        ground.opacity = Float(config.backgroundOpacity)
        ground.backgroundColor = NSColor(rgb: dark ? Self.base.dark : Self.base.light).cgColor
        card.backgroundColor = NSColor(rgb: config.background(dark: dark), alpha: config.gradientShown ? 1 - config.backgroundGradient : 1).cgColor
        for (layer, spot) in zip(layers, Self.spots) {
            let color = NSColor(rgb: dark ? spot.dark : spot.light)
            layer.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            // A layer's y runs up from the bottom. The radius is a fraction of the width and of the height.
            layer.startPoint = CGPoint(x: spot.x, y: 1 - spot.y)
            layer.endPoint = CGPoint(x: spot.x + spot.reach, y: 1 - spot.y + spot.reach)
        }
        CATransaction.commit()
        // The window's shadow follows what it shows, so it is made again for the new opacity.
        window?.invalidateShadow()
    }
}
