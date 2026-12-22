import AppKit

/// What the pages of the Settings window are made of: a page's groups, their rows, and a number's field and stepper.
extension SettingsWindow {
    /// The space between groups, between a group's parts and beside its label, and a row's.
    private static let groupSpacing: CGFloat = 14
    static let groupPartSpacing: CGFloat = 6
    private static let groupLabelInset: CGFloat = 4
    static let rowPadding = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
    static let rowMinHeight: CGFloat = 40
    static let boxRadius: CGFloat = 10
    /// A group's box, faint on the window's background (the mockup's --group).
    private static let groupFill = NSColor(name: nil) {
        $0.isDark ? NSColor(white: 1, alpha: 0.06) : NSColor(white: 1, alpha: 0.55)
    }
    /// The box of what could not be used, as the mockup draws it: its padding, and the design's orange (dark mode's,
    /// in both modes) as a faint fill and as its edge.
    private static let bannerPadding = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
    /// The box's fill and edge: the design's orange, faint.
    private static let bannerAlpha = (fill: CGFloat(0.14), edge: CGFloat(0.4))
    static let numberWidth: CGFloat = 52
    /// Font sizes are shown to a tenth of a point.
    private static let sizeFractionDigits = 1

    /// A page: the warning of what could not be used of its settings, then its groups.
    func makePage(_ page: Page, _ groups: [NSView]) -> NSView {
        let text = NSTextField(wrappingLabelWithString: "")
        text.font = .systemFont(ofSize: Chrome.text)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let warning = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)!)
        warning.contentTintColor = Chrome.warning
        let open = NSButton(title: String(localized: "Open"), target: self, action: #selector(openFile(_:)))
        open.controlSize = .small
        let content = NSStackView(views: [warning, text, open])
        // The sign and the button stay by the first line when the text runs to more.
        content.alignment = .top
        content.spacing = Self.spacing
        content.edgeInsets = Self.bannerPadding
        // An orange box, as the mockup draws a line that could not be read.
        let banner = Fill(Chrome.warning.withAlphaComponent(Self.bannerAlpha.fill), cornerRadius: Self.boxRadius)
        banner.edge = Chrome.warning.withAlphaComponent(Self.bannerAlpha.edge)
        banner.addSubview(content)
        content.pin(to: banner)
        banners[page] = (banner, text)
        let stack = FlippedStack(views: [banner] + groups)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.groupSpacing
        stack.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: Self.margin, right: Self.margin)
        for view in stack.arrangedSubviews {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -2 * Self.margin).isActive = true
        }
        return stack
    }

    /// Rows in a rounded box, as in System Settings, with a label above and a note below.
    static func group(_ label: String?, _ rows: [NSView], note: String? = nil) -> NSView {
        let box = Fill(groupFill, cornerRadius: boxRadius)
        let list = SettingsRows(views: rows)
        box.addSubview(list)
        list.pin(to: box)
        var parts: [NSView] = [box]
        if let label {
            let title = Chrome.label(label, size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)
            parts.insert(inset(title), at: 0)
        }
        if let note {
            let text = NSTextField(wrappingLabelWithString: note)
            text.font = .systemFont(ofSize: Chrome.smallText)
            text.textColor = .secondaryLabelColor
            parts.append(inset(text))
        }
        let stack = NSStackView(views: parts)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = groupPartSpacing
        for part in parts { part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    private static func inset(_ view: NSView) -> NSView {
        let stack = NSStackView(views: [view])
        stack.edgeInsets = NSEdgeInsets(top: 0, left: groupLabelInset, bottom: 0, right: groupLabelInset)
        return stack
    }

    /// A setting's row: its name, a line about it under that, and its control at the end.
    /// `detailField` is a detail the window changes later, in place of `detail`.
    static func row(_ name: String, detail: String? = nil, detailField: NSTextField? = nil, _ controls: [NSView]) -> NSView {
        var names: [NSView] = [NSTextField(labelWithString: name)]
        if let text = detailField ?? detail.map(NSTextField.init(wrappingLabelWithString:)) {
            text.font = .systemFont(ofSize: Chrome.smallText)
            text.textColor = .secondaryLabelColor
            names.append(text)
        }
        let nameStack = NSStackView(views: names)
        nameStack.orientation = .vertical
        nameStack.alignment = .leading
        nameStack.spacing = 0
        nameStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [nameStack, Chrome.spacer()] + controls)
        row.spacing = spacing
        row.edgeInsets = rowPadding
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: rowMinHeight).isActive = true
        return row
    }

    /// A number field and its stepper, kept in range.
    static func number<Bound: BinaryInteger>(_ field: NSTextField, _ stepper: NSStepper, range: ClosedRange<Bound>) {
        number(field, stepper, range: Double(range.lowerBound)...Double(range.upperBound), fractions: false)
    }

    static func number(_ field: NSTextField, _ stepper: NSStepper, range: ClosedRange<Double>, fractions: Bool) {
        let formatter = NumberFormatter()
        formatter.minimum = range.lowerBound as NSNumber
        formatter.maximum = range.upperBound as NSNumber
        formatter.maximumFractionDigits = fractions ? sizeFractionDigits : 0
        field.formatter = formatter
        field.alignment = .right
        field.cell?.sendsActionOnEndEditing = true
        field.widthAnchor.constraint(equalToConstant: numberWidth).isActive = true
        stepper.minValue = range.lowerBound
        stepper.maxValue = range.upperBound
        stepper.valueWraps = false
    }
}
