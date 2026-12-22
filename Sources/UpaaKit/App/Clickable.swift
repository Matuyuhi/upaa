import AppKit

/// A Fill that runs an action when clicked (the right panel's files and links). On, it has the pill color and a
/// faint shadow. Under the pointer and held down it lightens and darkens, and lets go of the click as a button does:
/// on release over it.
final class Clickable: NSView {
    private let fill: Fill
    var onClick: (() -> Void)?
    var isOn: Bool {
        didSet { show() }
    }
    private var hovered = false {
        didSet { show() }
    }
    private var pressed = false {
        didSet { show() }
    }

    init(cornerRadius: CGFloat, selected: Bool, _ views: [NSView], spacing: CGFloat = 0, vertical: Bool = false,
         padding: NSEdgeInsets) {
        fill = Fill(selected ? Chrome.pill : .clear, cornerRadius: cornerRadius)
        isOn = selected
        super.init(frame: .zero)
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.spacing = spacing
        stack.edgeInsets = padding
        fill.layer?.shadowOffset = CGSize(width: 0, height: Chrome.pillShadow.y)
        fill.layer?.shadowRadius = Chrome.pillShadow.radius
        fill.layer?.shadowOpacity = selected ? Chrome.pillShadow.opacity : 0
        addSubview(fill)
        fill.pin(to: self)
        addSubview(stack)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The click goes to this view, not to the labels in it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self))
    }

    /// VoiceOver's press, where the view is made a button.
    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return onClick != nil
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    /// A Control-click on a row with a menu goes on to NSView, which shows the menu, as a right click does.
    override func mouseDown(with event: NSEvent) {
        guard menu == nil || !event.modifierFlags.contains(.control) else { return super.mouseDown(with: event) }
        pressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        pressed = bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        onClick?()
    }

    private func show() {
        fill.color = pressed ? Chrome.pressed : isOn ? Chrome.pill : hovered ? Chrome.hover : .clear
        fill.layer?.shadowOpacity = isOn && !pressed ? Chrome.pillShadow.opacity : 0
    }
}
