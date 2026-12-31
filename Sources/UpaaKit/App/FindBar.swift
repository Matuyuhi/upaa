import AppKit

/// The find bar (Cmd-F, design M5): a capsule of glass floating over the bottom of a pane, with the text to find and
/// the selected match's place among those found, then the buttons for the previous and next match and for closing it.
/// The text sits on the glass itself, with no capsule of its own, since glass is not layered on glass.
/// Return and Shift-Return go to the next and the previous match, and Escape closes it.
final class FindBar: OverPane, NSTextFieldDelegate {
    let field: NSTextField
    /// The field took the keyboard.
    var onFocus: (() -> Void)?
    private let count = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor)
    /// The text changed.
    var onChange: ((String) -> Void)?
    /// Return or a button asked for another match: the next older one, or the next newer one with back.
    var onMove: ((_ back: Bool) -> Void)?
    var onClose: (() -> Void)?

    /// Sizes from the design's find bar (M5): the text's width, the height of the text and of each button, the capsule's
    /// corner and its insets, the space between its parts, and the shadow it casts where it is not Liquid Glass.
    private static let fieldWidth: CGFloat = 220
    private static let controlSize: CGFloat = 30
    private static let cornerRadius: CGFloat = 20
    private static let inset: CGFloat = 5
    private static let fieldInset = (left: CGFloat(12), right: CGFloat(6))
    private static let spacing: CGFloat = 6
    private static let shadow = (opacity: Float(0.18), radius: CGFloat(15), y: CGFloat(-10))

    /// The buttons, by their tags.
    private enum Action: Int { case previous, next, close }

    /// Tells when it takes the keyboard, as the one of QuestionBox does.
    private final class Field: NSTextField {
        var onFocus: (() -> Void)?

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            onFocus?()
            return true
        }
    }

    init() {
        let field = Field()
        self.field = field
        super.init(frame: .zero)
        field.onFocus = { [weak self] in self?.onFocus?() }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: Chrome.largeText)
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderString = String(localized: "Find")
        field.setAccessibilityLabel(String(localized: "Find"))
        field.delegate = self
        count.font = .monospacedDigitSystemFont(ofSize: Chrome.smallText, weight: .regular)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        count.setContentHuggingPriority(.required, for: .horizontal)

        let entry = NSStackView(views: [field, count])
        entry.spacing = Self.spacing
        entry.edgeInsets = NSEdgeInsets(top: 0, left: Self.fieldInset.left, bottom: 0, right: Self.fieldInset.right)
        let row = NSStackView(views: [
            entry,
            button("chevron.left", String(localized: "Find Previous"), .previous),
            button("chevron.right", String(localized: "Find Next"), .next),
            button("xmark", String(localized: "Close Find"), .close),
        ])
        row.spacing = Self.spacing
        row.edgeInsets = NSEdgeInsets(top: Self.inset, left: Self.inset, bottom: Self.inset, right: Self.inset)
        NSLayoutConstraint.activate([
            entry.widthAnchor.constraint(equalToConstant: Self.fieldWidth),
            entry.heightAnchor.constraint(equalToConstant: Self.controlSize),
        ])

        // Liquid Glass where macOS has it (26 and later). Before that, the window's own blur, with the design's shadow.
        let glass: NSView
        if #available(macOS 26.0, *) {
            let effect = NSGlassEffectView()
            effect.cornerRadius = Self.cornerRadius
            effect.contentView = row
            glass = effect
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.blendingMode = .withinWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = Self.cornerRadius
            effect.layer?.masksToBounds = true
            effect.addSubview(row)
            glass = effect
            wantsLayer = true
            layer?.shadowOpacity = Self.shadow.opacity
            layer?.shadowRadius = Self.shadow.radius
            layer?.shadowOffset = CGSize(width: 0, height: Self.shadow.y)
        }
        row.pin(to: glass)
        addSubview(glass)
        glass.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// A press on the bar outside the text and the buttons.
    override func mouseDown(with event: NSEvent) {
        if field.currentEditor() == nil { window?.makeFirstResponder(field) }
    }

    /// Shows "selected/found", or nothing while there is no text to find.
    func show(count: (selected: Int, total: Int)) {
        self.count.stringValue = field.stringValue.isEmpty ? "" : "\(count.selected)/\(count.total)"
    }

    private func button(_ symbol: String, _ name: String, _ action: Action) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: name)!, target: self,
                              action: #selector(press(_:)))
        button.isBordered = false
        button.tag = action.rawValue
        button.toolTip = name
        button.symbolConfiguration = .init(pointSize: Chrome.largeText, weight: .medium)
        button.contentTintColor = action == .close ? .secondaryLabelColor : .labelColor
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Self.controlSize),
            button.heightAnchor.constraint(equalToConstant: Self.controlSize),
        ])
        return button
    }

    @objc private func press(_ sender: NSButton) {
        let action = Action(rawValue: sender.tag)
        if action == .close { onClose?() } else { onMove?(action == .previous) }
    }

    func controlTextDidChange(_ notification: Notification) {
        onChange?(field.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            onMove?(NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false)
        case #selector(NSResponder.cancelOperation(_:)):
            onClose?()
        default:
            return false
        }
        return true
    }
}
