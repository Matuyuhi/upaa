import AppKit

/// One tab along the top: its name, a dot before it for output not seen yet, and a close button at its left while the
/// pointer is on it, in place of the dot. A name cut short shows whole under the pointer (#444).
final class TabStripTab: NSView {
    let id: UUID
    /// 1 while the tab is open, 0 once it is closing, and how far it has come toward that.
    var target: CGFloat = 1
    var shown: CGFloat = 0
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var title = "" {
        didSet {
            guard title != oldValue else { return }
            label.stringValue = title
            placeName()
        }
    }
    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            label.font = Self.font(selected: isSelected)
            placeName()
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    /// What the dot means, or nil for no dot.
    var dot: String? {
        didSet { needsDisplay = true }
    }
    /// Its Claude Code waits for the user: an orange dot, even while the tab is selected.
    var waiting = false {
        didSet { needsDisplay = true }
    }
    /// A bell not seen yet: an orange bell in the dot's place, unless its Claude Code waits.
    var bell = false {
        didSet { needsDisplay = true }
    }
    /// The name's color and the tint behind it (#302); a tinted tab shows its tint in the selected pill's place.
    var colors = TabColors() {
        didSet {
            guard colors != oldValue else { return }
            label.textColor = colors.text?.textColor ?? .labelColor
            needsDisplay = true
        }
    }
    /// It opens a Claude Code session from last time when its turn comes (#382): drawn faded until then.
    var opening = false {
        didSet {
            guard opening != oldValue else { return }
            label.alphaValue = opening ? Chrome.openingTabAlpha : 1
            needsDisplay = true
        }
    }

    /// The project it is grouped under (TabStrip.Item).
    var project: Project?

    private let label = Chrome.label("", size: Chrome.text, expands: true)
    /// What a label keeps free on each side of its text.
    private static let labelMargin: CGFloat = 2

    /// A program's progress, a line between the name and the tab's bottom (#314).
    let progress = ProgressLine()
    /// How far the line's ends stay from the tab's, where its round ends are, and how far it is above the tab's bottom.
    private static let progressInset: CGFloat = 16
    private static let progressRise: CGFloat = 2
    private let close = NSButton()
    /// Sizes from the design (A3, 3): the close button's symbol and its place, and the room kept on each side of the
    /// name for it. The symbol is a point smaller than Chrome.closeSymbolSize, as the name is (Chrome.text, not
    /// Chrome.largeText).
    private static let closeSymbolSize: CGFloat = 9
    private static let closeInset: CGFloat = 6
    static let nameInset: CGFloat = 22
    /// Room for about four letters of the name, which the strip's narrowest tab keeps (#293).
    static let shortestName: CGFloat = 36
    private var hovering = false {
        didSet {
            close.isHidden = !hovering
            needsDisplay = true
        }
    }

    init(id: UUID) {
        self.id = id
        super.init(frame: .zero)
        wantsLayer = true
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: String(localized: "Close"))?
            .withSymbolConfiguration(.init(pointSize: Self.closeSymbolSize, weight: .semibold))
        close.isBordered = false
        close.isHidden = true
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = String(localized: "Close Tab (⌥⌘W)")
        close.target = self
        close.action = #selector(closeTab)
        label.lineBreakMode = .byTruncatingTail
        // The tab reads its name.
        label.cell?.setAccessibilityElement(false)
        addSubview(label)
        addSubview(close)
        addSubview(progress)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The name's width in the selected tab's weight, so that selecting a tab does not move the others, with room for
    /// the close button on each side, so that the name stays in the middle.
    var naturalWidth: CGFloat {
        ceil((title as NSString).size(withAttributes: [.font: Self.font(selected: true)]).width) + 2 * Self.nameInset
    }

    private static func font(selected: Bool) -> NSFont {
        .systemFont(ofSize: Chrome.text, weight: selected ? .semibold : .regular)
    }

    /// Puts the name in the middle, as wide as it is or as there is room for; the dot follows it.
    private func placeName() {
        let size = label.fittingSize
        let width = max(0, min(size.width, bounds.width - 2 * (Self.nameInset - Self.labelMargin)))
        label.frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
                             width: width, height: size.height)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if opening { NSGraphicsContext.current?.cgContext.setAlpha(Chrome.openingTabAlpha) }
        let shape = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if let tint = colors.background {
            tint.tint(selected: isSelected).setFill()
            shape.fill()
        }
        if let back = isSelected ? (colors.background == nil ? Chrome.pill : nil) : hovering ? Chrome.hover : nil {
            back.setFill()
            shape.fill()
        }
        // The dot sits a gap before the name.
        if dot != nil, !hovering {
            let end = label.frame.minX + Self.labelMargin - Chrome.dotGap
            // The symbol takes its color now, in the tab's light or dark mode.
            if bell, !waiting, let color = Chrome.warning.usingColorSpace(.sRGB),
               let image = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)?.withSymbolConfiguration(
                   NSImage.SymbolConfiguration(pointSize: Chrome.bellSize, weight: .regular)
                       .applying(NSImage.SymbolConfiguration(paletteColors: [color]))) {
                image.draw(in: NSRect(x: end - image.size.width, y: (bounds.height - image.size.height) / 2,
                                      width: image.size.width, height: image.size.height))
            } else {
                (waiting ? Chrome.warning : NSColor.controlAccentColor).setFill()
                NSBezierPath(ovalIn: NSRect(x: end - Chrome.dotSize, y: (bounds.height - Chrome.dotSize) / 2,
                                            width: Chrome.dotSize, height: Chrome.dotSize)).fill()
            }
        }
    }

    /// The strip sets the tab's frame as it animates; the name, the close button, the progress and the drawing follow it
    /// at once.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeName()
        close.frame = NSRect(x: Self.closeInset, y: (bounds.height - Chrome.closeSize) / 2, width: Chrome.closeSize,
                             height: Chrome.closeSize)
        progress.frame = NSRect(x: Self.progressInset, y: Self.progressRise,
                                width: max(0, bounds.width - 2 * Self.progressInset), height: Chrome.progressHeight)
    }

    /// Everything but the close button goes to the strip, which tells a click from a drag.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === close ? close : hit == nil ? nil : self
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The strip's menu for the tab.
    override func menu(for event: NSEvent) -> NSMenu? { superview?.menu(for: event) }

    override func mouseEntered(with event: NSEvent) { hovering = true }

    override func mouseExited(with event: NSEvent) { hovering = false }

    @objc private func closeTab() { onClose?() }

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { target == 1 }

    override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }

    /// The subrole VoiceOver reads as "tab", which Safari's tabs have; AppKit names no constant for it.
    private static let tabSubrole = NSAccessibility.Subrole(rawValue: "AXTabButton")

    override func accessibilitySubrole() -> NSAccessibility.Subrole? { Self.tabSubrole }

    /// The name, then what the dot means, and that the tab opens soon while it is faded, as the tab list's row reads them.
    override func accessibilityLabel() -> String? {
        [title, dot, opening ? String(localized: "Opens soon") : nil].compactMap { $0 }.joined(separator: ", ")
    }

    override func accessibilityValue() -> Any? { isSelected }

    /// The close button shows only under the pointer, so VoiceOver closes the tab with an action.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [NSAccessibilityCustomAction(name: String(localized: "Close Tab")) { [weak self] in
            self?.onClose?()
            return true
        }]
    }

    override func accessibilityPerformPress() -> Bool {
        onSelect?()
        return true
    }
}
