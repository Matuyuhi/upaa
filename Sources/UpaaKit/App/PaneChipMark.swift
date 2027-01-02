import AppKit

/// The mark on a folded pane's chip (PaneChip): part of a ring while something runs in it, a check or a cross for how its last
/// command ended, a dot while it waits for the user, and a prompt's mark when nothing runs. The chip says the same in words.
final class PaneChipMark: NSView {
    private let state: PaneState

    /// Sizes from the design: the mark's box, the symbols in it, the ring, and how much of it is colored.
    private static let size: CGFloat = 12, symbolSize: CGFloat = 10, promptSize: CGFloat = 8
    private static let ring = (radius: CGFloat(4.3), width: CGFloat(1.8), share: CGFloat(0.35))
    /// A full turn, and the top of the ring, where the colored part starts.
    private static let turn: CGFloat = 360, top: CGFloat = 90

    init(_ state: PaneState) {
        self.state = state
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.size, height: Self.size) }

    override func draw(_ dirtyRect: NSRect) {
        switch state {
        case .idle: draw("chevron.right", size: Self.promptSize, colors: [.secondaryLabelColor])
        case .running: drawRing()
        case .asking:
            Chrome.warning.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: (bounds.width - Chrome.dotSize) / 2, dy: (bounds.height - Chrome.dotSize) / 2)).fill()
        case .succeeded: draw("checkmark.circle.fill", size: Self.symbolSize, colors: [.white, Chrome.succeeded])
        case .failed: draw("xmark.circle.fill", size: Self.symbolSize, colors: [.white, Chrome.failed])
        }
    }

    private func draw(_ symbol: String, size: CGFloat, colors: [NSColor]) {
        let style = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: colors))
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return }
        image.draw(in: NSRect(x: bounds.midX - image.size.width / 2, y: bounds.midY - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
    }

    private func drawRing() {
        for (part, color) in [(1, NSColor.quaternaryLabelColor), (Self.ring.share, Chrome.running)] {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: bounds.midX, y: bounds.midY), radius: Self.ring.radius,
                          startAngle: Self.top, endAngle: Self.top - part * Self.turn, clockwise: true)
            arc.lineWidth = Self.ring.width
            arc.lineCapStyle = .round
            color.setStroke()
            arc.stroke()
        }
    }
}
