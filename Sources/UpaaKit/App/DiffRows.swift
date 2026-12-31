import AppKit

/// The rows of the Changes panel's diff, one for each of its lines near those in sight; when the diff changes, a line that stays
/// keeps its row. A click on a row gives its line to onOpen. While the tab has a Claude Code, the row under the pointer is marked and has a
/// button at its end, which gives the line to onAsk (#491).
final class DiffRows: SightView, NSGestureRecognizerDelegate {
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

    private var lines: [DiffLine] = []
    /// The row under the pointer.
    private var hovered: Int? {
        didSet { if hovered != oldValue { showButton() } }
    }
    private let mark = Fill(Chrome.hover)
    private let pill = AskPill()
    private let button = NSButton()

    /// How wide the button is, and how far it sits from the row's end.
    private static let buttonWidth: CGFloat = 26
    private static let buttonInset: CGFloat = 6
    private static var askTitle: String { String(localized: "Ask Claude About This Line") }

    init(width: CGFloat, isVoiceOverOn: @escaping () -> Bool) {
        super.init(isVoiceOverOn: isVoiceOverOn)
        setFrameSize(NSSize(width: width, height: 0))
        button.image = AskPill.bubble(Self.askTitle)
        button.isBordered = false
        button.contentTintColor = .controlAccentColor
        button.target = self
        button.action = #selector(askLine)
        let click = NSClickGestureRecognizer(target: self, action: #selector(openLine(_:)))
        click.delegate = self
        addGestureRecognizer(click)
        // Over the rows.
        for view in [mark, pill, button] {
            view.isHidden = true
            addSubview(view)
        }
    }

    /// The row of a line that stays goes to the same text in the new diff, whichever of the lines with that text it is.
    private struct Key: Hashable {
        let text: Substring, isHeading: Bool
        /// How many lines with the text come before it.
        let before: Int
    }

    func show(_ new: [DiffLine]) {
        guard new != lines else { return }
        hovered = nil
        lines = new
        var counts: [Key: Int] = [:]
        let keys = new.map { line in
            let first = Key(text: line.text, isHeading: line.isHeading, before: 0)
            defer { counts[first, default: 0] += 1 }
            return Key(text: line.text, isHeading: line.isHeading, before: counts[first] ?? 0)
        }
        show(keys, arrange: { width in
            Self.column(DiffRow.heights(of: new, width: width).map { (0, 0, $0) }, width: width)
        }, make: { [weak self] index in
            let row = DiffRow(new[index])
            self?.setAction(row, new[index])
            return row
        })
        setActions()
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
        followPointer()
    }

    /// Rows also come under a pointer that stays: as the panel scrolls, and when the diff changes.
    private func followPointer() {
        if let window, NSApplication.shared.isActive { follow(window.mouseLocationOutsideOfEventStream) }
    }

    override func mouseEntered(with event: NSEvent) { follow(event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { follow(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { hovered = nil }

    /// A row that wraps at another width has another height.
    override func layout() {
        super.layout()
        followPointer()
        showButton()
    }

    /// pointer is a point in the window.
    private func follow(_ pointer: NSPoint) {
        let point = convert(pointer, from: nil)
        hovered = visibleRect.contains(point) ? row(at: point) : nil
    }

    private func row(at point: NSPoint) -> Int? {
        places.firstIndex { $0.contains(point) }
    }

    private func showButton() {
        let row = hovered.flatMap { claude != nil && lines[$0].isInFile ? places[$0] : nil }
        for view in [mark, pill, button] { view.isHidden = row == nil }
        guard let row else { return }
        mark.frame = row
        // In the middle of the row's first line.
        let size = NSSize(width: Self.buttonWidth, height: AskPill.height)
        pill.frame = NSRect(origin: NSPoint(x: row.maxX - Self.buttonInset - size.width,
                                            y: row.minY + (DiffRow.lineHeight - size.height) / 2), size: size)
        button.frame = pill.frame
        button.isEnabled = claude != .asking
        button.toolTip = claude == .asking ? String(localized: "Claude is waiting") : Self.askTitle
    }

    private func setActions() {
        for (index, line) in lines.enumerated() {
            if let row = view(at: index) as? DiffRow { setAction(row, line) }
        }
    }

    /// The button shows only under the pointer, so VoiceOver asks with an action of the line.
    private func setAction(_ row: DiffRow, _ line: DiffLine) {
        guard line.isInFile else { return }
        let action = NSAccessibilityCustomAction(name: Self.askTitle) { [weak self] in
            self?.onAsk?(line)
            return true
        }
        row.label.setAccessibilityCustomActions(claude == nil || claude == .asking ? [] : [action])
    }
}
