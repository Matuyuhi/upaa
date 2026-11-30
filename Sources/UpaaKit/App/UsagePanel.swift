import AppKit

/// How much of each AI coding tool's quota is used (Usage), under the tab list: for each of a tool's limits, its name
/// with the percent used and the time left until it resets, over a bar as wide as the list.
final class UsagePanel: NSView {
    private let rows = NSStackView()
    /// Whether the heading has a close button: under the tab list it does, in a popover, which closes on a click
    /// outside it as the update notice does, it does not.
    private let closable: Bool
    /// Called with the rows' height each time they are made again, so that whatever holds the panel can fit it.
    var onResize: ((CGFloat) -> Void)?
    /// The space above a tool's name and above each of its limits, and between a limit's line and its bar.
    private static let gap = (tool: CGFloat(10), limit: CGFloat(6), bar: CGFloat(3))
    /// The bar turns orange from this percent used, and red from the next.
    private static let warning = 70.0, critical = 90.0
    private static let full = 100.0
    private static let timeLeft: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        return formatter
    }()

    init(frame: NSRect, closable: Bool) {
        self.closable = closable
        super.init(frame: frame)
        let scroll = Chrome.scroller(rows)
        addSubview(scroll)
        scroll.pin(to: self)
        show()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Shows the last read, and reads again when it is due.
    func refresh() {
        show()
        Usage.read { [weak self] in self?.show() }
    }

    /// The rows' height at the panel's width.
    var contentHeight: CGFloat {
        layoutSubtreeIfNeeded()
        return rows.frame.height
    }

    /// The time left until a reset moves each minute, so the rows are made again on each refresh.
    private func show() {
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let label = Chrome.label(String(localized: "Usage"), size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor)
        add(closable ? Chrome.panelHeading(label, close: #selector(TabbedWindow.toggleUsagePanel(_:))) : label)
        if let tools = Usage.tools {
            for tool in tools {
                add(Chrome.label(tool.name, size: Chrome.text, weight: .semibold), top: Self.gap.tool)
                if let problem = tool.problem { add(note(problem), top: Self.gap.limit) }
                if tool.problem == nil, tool.limits.isEmpty { add(note(String(localized: "No limit")), top: Self.gap.limit) }
                for limit in tool.limits { add(line(limit), top: Self.gap.limit) }
            }
        } else {
            add(note(String(localized: "Reading…")), top: Self.gap.limit)
        }
        onResize?(contentHeight)
    }

    /// 5h                42% · ↻2h 10m
    /// ━━━━━━━──────────────
    private func line(_ limit: Usage.Limit) -> NSView {
        var value = "\(Int(limit.usedPercent.rounded()))%"
        if let resets = limit.resets, let left = Self.timeLeft.string(from: max(0, resets.timeIntervalSinceNow)) {
            value += " · ↻" + left
        }
        let text = NSStackView(views: [
            Chrome.label(limit.name, size: Chrome.smallText, color: .secondaryLabelColor), NSView(),
            Chrome.label(value, size: Chrome.smallText, mono: true, color: .secondaryLabelColor),
        ])
        // The design's red, orange and green (A3, 7).
        let color = limit.usedPercent >= Self.critical ? Chrome.removed
            : limit.usedPercent >= Self.warning ? Chrome.warning : Chrome.added
        let line = NSStackView(views: [text, Bar(used: min(max(limit.usedPercent / Self.full, 0), 1), color: color)])
        line.orientation = .vertical
        line.spacing = Self.gap.bar
        for view in line.arrangedSubviews { view.widthAnchor.constraint(equalTo: line.widthAnchor).isActive = true }
        return line
    }

    private func note(_ text: String) -> NSView {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: Chrome.smallText)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func add(_ view: NSView, top: CGFloat = 0) {
        rows.addFullWidth(view, inset: Chrome.noteInset)
        if let previous = rows.arrangedSubviews.dropLast().last { rows.setCustomSpacing(top, after: previous) }
    }
}

/// A thin capsule, filled from the left as far as a limit is used.
private final class Bar: NSView {
    private let used: CGFloat
    private let color: NSColor
    private static let height: CGFloat = 4

    init(used: Double, color: NSColor) {
        self.used = CGFloat(used)
        self.color = color
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.height) }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        guard used > 0 else { return }
        // At least as wide as it is high, so that a little use is still a round end.
        var filled = bounds
        filled.size.width = max(bounds.height, bounds.width * used)
        color.setFill()
        NSBezierPath(roundedRect: filled, xRadius: radius, yRadius: radius).fill()
    }
}
