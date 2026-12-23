import AppKit

/// The rows of the Changes panel's diff, one for each of its lines. A click on a row gives its line to onOpen. While the
/// tab has a Claude Code, the row under the pointer is marked and has a button at its end, which gives the line to onAsk
/// (#491).
final class DiffRows: NSStackView, NSGestureRecognizerDelegate {
    var onOpen: ((DiffLine) -> Void)?
    var onAsk: ((DiffLine) -> Void)?
    /// What the Claude Code that gets the lines is doing, nil without one. While it waits for the user the button is off,
    /// since the line would go into the answer.
    var claude: ClaudeStatus? {
        didSet {
            guard claude != oldValue else { return }
            showButton()
            setActions()
        }
    }

    private let lines: [DiffLine]
    /// The row under the pointer.
    private var hovered: Int? {
        didSet { if hovered != oldValue { showButton() } }
    }
    private let mark = Fill(Chrome.hover)
    private let pill = Fill(DiffRows.pillColor, cornerRadius: DiffRows.pillShape.radius)
    private let button = NSButton()

    /// The button as designed (the picture chosen for #491): its pill's size and corner, how far it sits from the row's
    /// end, its symbol, its color, which is opaque over the line's text, and its shadow.
    private static let pillShape = (size: NSSize(width: 26, height: 22), radius: CGFloat(7), inset: CGFloat(6))
    private static let symbolSize: CGFloat = 11
    private static let pillColor = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 0x3a / 255, green: 0x3a / 255, blue: 0x42 / 255, alpha: 1) : .white
    }
    private static let pillShadow = (y: CGFloat(-1), blur: CGFloat(3), alpha: CGFloat(0.2))
    private static var askTitle: String { String(localized: "Ask Claude About This Line") }

    /// row makes a line's view.
    init(_ lines: [DiffLine], row: (DiffLine) -> NSView) {
        self.lines = lines
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 0
        lines.forEach { addFullWidth(row($0)) }

        button.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: Self.askTitle)?
            .withSymbolConfiguration(.init(pointSize: Self.symbolSize, weight: .medium))
        button.isBordered = false
        button.contentTintColor = .controlAccentColor
        button.target = self
        button.action = #selector(askLine)
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: Self.pillShadow.y)
        shadow.shadowBlurRadius = Self.pillShadow.blur
        shadow.shadowColor = NSColor(white: 0, alpha: Self.pillShadow.alpha)
        pill.shadow = shadow
        // Over the rows, which are not moved for them. The button is beside its pill, not in it, where its symbol cast a
        // shadow of its own below the pill.
        for view in [mark, pill, button] {
            view.isHidden = true
            addSubview(view)
        }
        let click = NSClickGestureRecognizer(target: self, action: #selector(openLine(_:)))
        click.delegate = self
        addGestureRecognizer(click)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func openLine(_ click: NSClickGestureRecognizer) {
        if let row = row(at: click.location(in: self)) { onOpen?(lines[row]) }
    }

    @objc private func askLine() {
        if let hovered { onAsk?(lines[hovered]) }
    }

    /// The button takes its own clicks, also while it is off.
    func gestureRecognizer(_ recognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        pill.isHidden || !pill.frame.contains(convert(event.locationInWindow, from: nil))
    }

    // MARK: The row under the pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp,
                                                              .inVisibleRect], owner: self))
        // Rows also come under a pointer that stays: as the panel scrolls, and when the diff changes.
        if let window, NSApplication.shared.isActive { follow(window.mouseLocationOutsideOfEventStream) }
    }

    override func mouseEntered(with event: NSEvent) { follow(event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { follow(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    /// A row that wraps at another width has another height.
    override func layout() {
        super.layout()
        showButton()
    }

    /// pointer is a point in the window.
    private func follow(_ pointer: NSPoint) {
        let point = convert(pointer, from: nil)
        hovered = visibleRect.contains(point) ? row(at: point) : nil
    }

    private func row(at point: NSPoint) -> Int? {
        arrangedSubviews.firstIndex { $0.frame.contains(point) }
    }

    private func showButton() {
        let row = hovered.flatMap { claude != nil && lines[$0].isInFile ? arrangedSubviews[$0].frame : nil }
        for view in [mark, pill, button] { view.isHidden = row == nil }
        guard let row else { return }
        mark.frame = row
        // In the middle of the row's first line.
        let size = Self.pillShape.size
        pill.frame = NSRect(origin: NSPoint(x: row.maxX - Self.pillShape.inset - size.width,
                                            y: row.maxY - (ChangesPanel.diffLineHeight + size.height) / 2), size: size)
        button.frame = pill.frame
        // TEMPORARY
        let variant = ProcessInfo.processInfo.environment["TMP_SHADOW"] ?? "1"
        if variant == "2" {
            pill.shadow = nil
            pill.layer?.shadowColor = .black
            pill.layer?.shadowOffset = CGSize(width: 0, height: -1)
            pill.layer?.shadowRadius = 3
            pill.layer?.shadowOpacity = 0.2
        }
        if variant != "1" {
            pill.layer?.shadowPath = CGPath(roundedRect: NSRect(origin: .zero, size: size), cornerWidth: 7, cornerHeight: 7, transform: nil)
        }
        if let layer = pill.layer {
            print("TMP shadow", variant, layer.shadowOffset, layer.shadowRadius, layer.shadowOpacity, layer.shadowPath == nil, layer.isGeometryFlipped, pill.layer?.superlayer?.isGeometryFlipped ?? false, layer.sublayers?.count ?? 0)
            fflush(stdout)
        }
        button.isEnabled = claude != .asking
        button.toolTip = claude == .asking ? String(localized: "Claude is waiting") : Self.askTitle
    }

    /// The button shows only under the pointer, so VoiceOver asks with an action of the line.
    private func setActions() {
        for (row, line) in zip(arrangedSubviews, lines) where line.isInFile {
            let action = NSAccessibilityCustomAction(name: Self.askTitle) { [weak self] in
                self?.onAsk?(line)
                return true
            }
            row.subviews.first?.setAccessibilityCustomActions(claude == nil || claude == .asking ? [] : [action])
        }
    }
}
