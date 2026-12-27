import AppKit

/// The toolbar's one line about the selected tab (design M5's header, #183): its name, › and the place, and the branch
/// in a capsule, and while the tab's Claude Code waits for the user, an orange dot and "Claude is waiting" in another
/// (#233), or what for and the line Claude Code said about it, in gray (#350). When the line has no room, the place
/// gives way first, shortened in the middle to a few letters, then the name, which the tab list shows too, to its start
/// (#543), and then Claude Code's line, both shortened at their end, so that what it asks can be read; the branch and the
/// rest of the waiting always show whole. Under the pointer, a part cut short shows whole over the line (#444).
final class Header: NSView {
    private let name = Chrome.label("", size: Chrome.largeText, weight: .semibold, expands: true)
    private let chevron = Chrome.label("›", size: Chrome.largeText, color: .secondaryLabelColor)
    private let place = Chrome.label("", size: Chrome.text, mono: true, color: .secondaryLabelColor, expands: true)
    private let branch = Chrome.label("", size: Chrome.smallText, mono: true)
    private let capsule = Fill(Chrome.pill)
    private let waiting = Fill(Chrome.pill)
    private let says = Chrome.label("", size: Chrome.smallText, color: Chrome.warning)
    private let line = Chrome.label("", size: Chrome.smallText, color: .secondaryLabelColor, expands: true)
    private let stack: NSStackView
    /// The toolbar does not narrow an item to fit, so the line is given the room left beside the toolbar's buttons, as
    /// the tabs along the top are (TabStrip.room): as wide as its parts, down to the name's start and the branch.
    var room: CGFloat = 0 {
        didSet { fit() }
    }
    private var natural: CGFloat = 0
    /// What the line shows, to leave the parts that stay the same: measuring them takes most of what a new name costs, and
    /// Claude Code changes its title as it works.
    private struct Words: Equatable {
        var name: String
        let place: String
        let branch: String?
        let says: String?
        let line: String
    }
    private var words: Words?
    /// The narrowest the line gets with what stands beside the name.
    private var kept = Header.leastPart
    /// Before the first tab is shown too: AppKit logs a warning for an item it measures with no width (#516).
    private var least = Header.leastPart
    private var width: NSLayoutConstraint!
    /// What each part keeps while another still has more than that to give.
    private lazy var leastPlace = place.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
    private lazy var leastName = name.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
    private lazy var leastLine = line.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)

    /// The design's gap between the parts and the capsule's padding (M5: 8, and 1 by 8).
    private static let spacing: CGFloat = 8
    private static let capsulePadding = NSEdgeInsets(top: 1, left: 8, bottom: 1, right: 8)
    /// A few letters: what the header at its narrowest has room for of the name and as much of Claude Code's line, and
    /// what leastPlace and leastLine keep.
    private static let leastPart: CGFloat = 40
    /// The start of a name, which leastName keeps.
    private static let nameStart: CGFloat = 100

    init() {
        branch.lineBreakMode = .byClipping
        branch.setContentCompressionResistancePriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let inCapsule = NSStackView(views: [branch])
        inCapsule.edgeInsets = Self.capsulePadding
        capsule.edge = Chrome.line
        capsule.addSubview(inCapsule)
        inCapsule.pin(to: capsule)
        let dot = NSImageView(image: NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)!)
        dot.symbolConfiguration = .init(pointSize: Chrome.dotSize, weight: .regular)
        dot.contentTintColor = Chrome.warning
        says.setContentCompressionResistancePriority(.required, for: .horizontal)
        line.lineBreakMode = .byTruncatingTail
        let inWaiting = NSStackView(views: [dot, says, line])
        inWaiting.spacing = Chrome.dotGap
        inWaiting.setCustomSpacing(Self.spacing, after: says)
        inWaiting.detachesHiddenViews = true
        inWaiting.edgeInsets = Self.capsulePadding
        waiting.edge = Chrome.line
        waiting.addSubview(inWaiting)
        inWaiting.pin(to: waiting)
        name.lineBreakMode = .byTruncatingTail
        stack = NSStackView(views: [name, chevron, place, capsule, waiting])
        stack.spacing = Self.spacing
        stack.alignment = .centerY
        stack.detachesHiddenViews = true
        super.init(frame: .zero)
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        width = widthAnchor.constraint(equalToConstant: least)
        // Each gives way in this order down to what it keeps, and once all are there, further with the name last.
        let parts = [place, name, line], kept = [leastPlace, leastLine, leastName]
        let low = NSLayoutConstraint.Priority.defaultLow.rawValue
        for (order, part) in parts.enumerated() {
            part.setContentCompressionResistancePriority(.init(low - Float(parts.count - order)), for: .horizontal)
        }
        for (order, width) in kept.enumerated() { width.priority = .init(low + Float(order)) }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            width,
        ] + kept)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layout() {
        super.layout()
        capsule.layer?.cornerRadius = capsule.bounds.height / 2
        waiting.layer?.cornerRadius = waiting.bounds.height / 2
    }

    /// The toolbar's title bar moves the window from here, as it does from the title it replaces.
    override var mouseDownCanMoveWindow: Bool { true }

    /// waiting is what the capsule says while the tab's Claude Code waits (line "" without Claude Code's), nil otherwise.
    func show(name: String, place: String, branch: String?, waiting: (words: String, line: String)?) {
        let new = Words(name: name, place: place, branch: branch, says: waiting?.words, line: waiting?.line ?? "")
        guard new != words else { return }
        var renamed = words
        renamed?.name = name
        words = new
        self.name.stringValue = name
        leastName.constant = min(self.name.intrinsicContentSize.width, Self.nameStart)
        if renamed != new { show(beside: new) }
        natural = stack.fittingSize.width
        least = min(natural, kept)
        fit()
    }

    private func show(beside words: Words) {
        place.stringValue = words.place
        chevron.isHidden = words.place.isEmpty
        place.isHidden = words.place.isEmpty
        branch.stringValue = words.branch ?? ""
        capsule.isHidden = words.branch == nil
        waiting.isHidden = words.says == nil
        says.stringValue = words.says ?? ""
        line.stringValue = words.line
        line.isHidden = words.line.isEmpty
        for (part, width) in [(place, leastPlace), (line, leastLine)] {
            width.constant = min(part.intrinsicContentSize.width, Self.leastPart)
        }
        // The capsules always show whole, but for what of Claude Code's line can give way.
        let whole = [capsule, waiting].filter { !$0.isHidden }.map { $0.fittingSize.width + Self.spacing }
        let lineGives = line.isHidden ? 0 : max(0, line.fittingSize.width - Self.leastPart)
        kept = Self.leastPart + whole.reduce(0, +) - lineGives
    }

    private func fit() {
        let fitted = max(least, min(natural, room))
        if width.constant != fitted { width.constant = fitted }
    }
}
