import AppKit

/// A program's progress as a thin line along the bottom of its tab (#314): filled as far as the program says it is
/// done, a short part that goes back and forth when it gives no percentage, red when it failed. Clear without one: it
/// fades in and out where it is on screen, and a tab's row built anew with a progress has its line at once.
final class ProgressLine: NSView {
    var progress: TerminalSession.Progress? {
        didSet {
            guard progress != oldValue else { return }
            needsDisplay = true
            let alpha: CGFloat = progress == nil ? 0 : 1
            guard window != nil else { return alphaValue = alpha }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Chrome.animation
                animator().alphaValue = alpha
            }, completionHandler: { [weak self] in
                // What it showed last stays while it fades out.
                if let self, self.progress == nil { self.bar.removeAnimation(forKey: Self.sweepKey) }
            })
        }
    }

    private let bar = CALayer()
    private static let sweepKey = "sweep"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Chrome.progressHeight / 2
        layer?.masksToBounds = true
        layer?.addSublayer(bar)
        alphaValue = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The tab under the line takes the clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var wantsUpdateLayer: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    /// A layer loses its animation while its view is out of a window (the tabs moving between the list and the top).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsDisplay = true
    }

    override func updateLayer() {
        // Called with this view's appearance current, so the colors resolve for light or dark mode.
        guard let layer, let progress else { return }
        layer.backgroundColor = Chrome.pill.cgColor
        bar.backgroundColor = (progress.failed ? NSColor.systemRed : .controlAccentColor).cgColor
        let width = bounds.width * CGFloat(progress.done ?? Chrome.progressSegment)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.frame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        CATransaction.commit()
        bar.removeAnimation(forKey: Self.sweepKey)
        guard progress.done == nil else { return }
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = width / 2
        sweep.toValue = bounds.width - width / 2
        sweep.duration = Chrome.progressSweep
        sweep.autoreverses = true
        sweep.repeatCount = .infinity
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        bar.add(sweep, forKey: Self.sweepKey)
    }
}
