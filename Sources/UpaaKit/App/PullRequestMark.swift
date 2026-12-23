import AppKit

/// The mark before a pull request in the links panel (#490): that its CI passed or failed, a ring filled as far as its CI
/// is, empty when there is none, or that it is merged. The words beside it say the same.
final class PullRequestMark: NSView {
    private let state: PullRequestState

    /// Sizes from the design: the mark's box, the symbol in it, and the ring.
    private static let size: CGFloat = 18, symbolSize: CGFloat = 12.5
    private static let ring = (radius: CGFloat(5.6), width: CGFloat(1.8))
    /// Merged, from the box's middle: three commits, the line between the first two, and the branch from the first to the
    /// third.
    private static let commits = (at: [NSPoint(x: -3.4, y: -4.4), NSPoint(x: -3.4, y: 4.4), NSPoint(x: 3.6, y: 0.6)],
                                  radius: CGFloat(1.6), width: CGFloat(1.2))
    private static let branch = (top: NSPoint(x: -3.4, y: -3), bottom: NSPoint(x: -3.4, y: 3), end: NSPoint(x: 2, y: 0.6),
                                 bend: (NSPoint(x: -2.9, y: -0.6), NSPoint(x: -1.1, y: 0.6)))
    /// Behind a white check or cross: in dark mode darker than the words' green and red, which white is hard to see on.
    private static let passed = NSColor(name: nil) { NSColor(rgb: $0.isDark ? 0x3f9a4a : 0x1a7f1a) }
    private static let failed = NSColor(name: nil) { NSColor(rgb: $0.isDark ? 0xd9544c : 0xb31d28) }
    /// A full turn, and the top of the ring, where it starts to fill.
    private static let turn: CGFloat = 360, top: CGFloat = -90

    init(_ state: PullRequestState) {
        self.state = state
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.size, height: Self.size) }

    override func draw(_ dirtyRect: NSRect) {
        switch (state.stage, state.checks) {
        case (.merged, _): drawMerged()
        case (.closed, _): draw("xmark.circle.fill", .secondaryLabelColor)
        case (.open, .passed?): draw("checkmark.circle.fill", Self.passed)
        case (.open, .failed?): draw("xmark.circle.fill", Self.failed)
        case (.open, .running(let done, let all)?): drawRing(CGFloat(done) / CGFloat(all))
        case (.open, nil): drawRing(0)
        }
    }

    private func draw(_ symbol: String, _ color: NSColor) {
        let style = NSImage.SymbolConfiguration(pointSize: Self.symbolSize, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white, color]))
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return }
        image.draw(in: NSRect(x: bounds.midX - image.size.width / 2, y: bounds.midY - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
    }

    private func drawRing(_ done: CGFloat) {
        for (part, color) in [(1, NSColor.quaternaryLabelColor), (done, Chrome.running)] where part > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: bounds.midX, y: bounds.midY), radius: Self.ring.radius,
                          startAngle: Self.top, endAngle: Self.top + part * Self.turn)
            arc.lineWidth = Self.ring.width
            arc.lineCapStyle = .round
            color.setStroke()
            arc.stroke()
        }
    }

    private func drawMerged() {
        let path = NSBezierPath()
        path.move(to: Self.branch.top)
        path.line(to: Self.branch.bottom)
        path.move(to: Self.branch.top)
        path.curve(to: Self.branch.end, controlPoint1: Self.branch.bend.0, controlPoint2: Self.branch.bend.1)
        for commit in Self.commits.at {
            path.append(NSBezierPath(ovalIn: NSRect(origin: commit, size: .zero).insetBy(dx: -Self.commits.radius, dy: -Self.commits.radius)))
        }
        path.transform(using: AffineTransform(translationByX: bounds.midX, byY: bounds.midY))
        path.lineWidth = Self.commits.width
        path.lineCapStyle = .round
        Chrome.merged.setStroke()
        path.stroke()
    }
}
