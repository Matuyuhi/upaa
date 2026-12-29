import AppKit

/// A box over a pane that asks something: a heading with a symbol, what each kind of box adds, and the buttons. Not glass,
/// since its buttons have words. It takes the keys only while the keyboard is in it, so what is typed into another pane never
/// answers it.
class PaneBox: NSView, NSMenuItemValidation {
    /// What the box holds, from top to bottom.
    let parts = NSStackView()
    private var leaving = false

    /// The box's distance from the pane's edges, and the widest it gets.
    static let margin: CGFloat = 10
    static let maxWidth: CGFloat = 460
    /// Sizes from the design (#540): the corner, the insets, the spaces between the lines and before the parts and the
    /// buttons, the symbol, and the shadow.
    private static let cornerRadius: CGFloat = 12
    static let insets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
    private static let lineSpacing: CGFloat = 4
    static let partSpacing: CGFloat = 10
    private static let buttonSpacing: CGFloat = 8
    private static let symbolWidth: CGFloat = 18
    private static let shadow = (opacity: Float(0.25), radius: CGFloat(12), y: CGFloat(-5))

    init() {
        super.init(frame: .zero)
        let ground = Fill(.windowBackgroundColor, cornerRadius: Self.cornerRadius)
        ground.edge = Chrome.line
        addSubview(ground)
        ground.pin(to: self)
        wantsLayer = true
        layer?.shadowOpacity = Self.shadow.opacity
        layer?.shadowRadius = Self.shadow.radius
        layer?.shadowOffset = CGSize(width: 0, height: Self.shadow.y)

        parts.orientation = .vertical
        parts.alignment = .leading
        parts.spacing = Self.partSpacing
        parts.edgeInsets = Self.insets
        addSubview(parts)
        parts.pin(to: self)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Adds the title, which also names the box to VoiceOver, with a symbol before it. Returns the lines, for those that
    /// follow the title.
    func addHeading(_ title: String, symbol: String, tint: NSColor) -> NSStackView {
        setAccessibilityLabel(title)
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        image.symbolConfiguration = .init(pointSize: Chrome.largeText, weight: .regular)
        image.contentTintColor = tint
        image.widthAnchor.constraint(equalToConstant: Self.symbolWidth).isActive = true
        let words = NSStackView()
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = Self.lineSpacing
        words.addFullWidth(Self.wrapping(title, .systemFont(ofSize: Chrome.largeText, weight: .semibold)))
        let heading = NSStackView(views: [image, words])
        heading.alignment = .top
        // The words take the whole width. By default they would be as wide as the shortest line that does not wrap.
        heading.distribution = .fill
        heading.spacing = Self.lineSpacing
        parts.addFullWidth(heading)
        return words
    }

    /// Adds the buttons at the right end.
    func addButtons(_ buttons: [NSButton]) {
        let row = NSStackView(views: [Chrome.spacer()] + buttons)
        row.spacing = Self.buttonSpacing
        parts.addFullWidth(row)
    }

    /// The button that answers. It has no key: Return typed into the terminal is not for it.
    func mainButton(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelColor = .controlAccentColor
        return button
    }

    static func wrapping(_ text: String, _ font: NSFont) -> NSTextField {
        let label = WrappingLabel(wrappingLabelWithString: text)
        label.isSelectable = false
        label.font = font
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// Whether the keyboard is in the box: in a field, or on a button with macOS's Keyboard navigation.
    var hasKeyboard: Bool { (window?.firstResponder as? NSView)?.isDescendant(of: self) == true }

    /// Puts the box over the pane, in the middle and as wide as it gets there. Its place up or down is left to the caller.
    func add(over pane: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(self)
        let width = widthAnchor.constraint(equalTo: pane.widthAnchor, constant: -2 * Self.margin)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            width,
            widthAnchor.constraint(lessThanOrEqualToConstant: Self.maxWidth),
            centerXAnchor.constraint(equalTo: pane.centerXAnchor),
        ])
    }

    /// Fades in once it is in its place, and has VoiceOver say its title.
    func come() {
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            animator().alphaValue = 1
        }
        guard let window, let title = accessibilityLabel() else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: title, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    /// Fades out and goes. A click goes through it meanwhile, or the keyboard could go to a field that is about to be gone.
    func leave() {
        leaving = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            animator().alphaValue = 0
        }) { [self] in removeFromSuperview() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { leaving ? nil : super.hitTest(point) }

    // A press on the box outside its parts is the box's. Passed on, it would start a selection in the terminal behind.
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {}

    // Nor would another button's be a click for the program there.
    override func rightMouseDown(with event: NSEvent) {}

    override func otherMouseDown(with event: NSEvent) {}

    // The menus look for who takes Cmd-V from the box on, and would find the terminal behind too. A field in the box takes it
    // before this.
    @objc func paste(_ sender: Any?) {}

    @objc func pasteSelection(_ sender: Any?) {}

    func validateMenuItem(_ item: NSMenuItem) -> Bool { false }
}
