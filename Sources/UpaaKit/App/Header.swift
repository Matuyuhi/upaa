import AppKit

/// The toolbar's one line about the selected tab (design M5's header, #183): its name, › and the place, and the branch
/// in a capsule. When the line has no room, the place gives way first, shortened in the middle; the branch always
/// shows whole.
final class Header: NSView {
    private let name = Chrome.label("", size: Chrome.largeText, weight: .semibold)
    private let chevron = Chrome.label("›", size: Chrome.largeText, color: .secondaryLabelColor)
    private let place = Chrome.label("", size: Chrome.text, mono: true, color: .secondaryLabelColor)
    private let branch = Chrome.label("", size: Chrome.smallText, mono: true)
    private let capsule = Fill(Chrome.pill)
    private let stack: NSStackView
    /// The toolbar gives the line its own width, down to the name's start and the branch.
    private var natural: NSLayoutConstraint!
    private var least: NSLayoutConstraint!

    /// The design's gap between the parts and the capsule's padding (M5: 8, and 1 by 8).
    private static let spacing: CGFloat = 8
    private static let capsulePadding = NSEdgeInsets(top: 1, left: 8, bottom: 1, right: 8)
    /// How much of the name stays when the line is at its narrowest.
    private static let leastName: CGFloat = 40

    init() {
        branch.lineBreakMode = .byClipping
        branch.setContentCompressionResistancePriority(.required, for: .horizontal)
        let inCapsule = NSStackView(views: [branch])
        inCapsule.edgeInsets = Self.capsulePadding
        capsule.edge = Chrome.line
        capsule.addSubview(inCapsule)
        inCapsule.pin(to: capsule)
        // The place gives way before the name.
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.init(NSLayoutConstraint.Priority.defaultLow.rawValue + 1), for: .horizontal)
        stack = NSStackView(views: [name, chevron, place, capsule])
        stack.spacing = Self.spacing
        stack.alignment = .centerY
        stack.detachesHiddenViews = true
        super.init(frame: .zero)
        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        natural = widthAnchor.constraint(lessThanOrEqualToConstant: 0)
        least = widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            natural, least,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layout() {
        super.layout()
        capsule.layer?.cornerRadius = capsule.bounds.height / 2
    }

    /// The toolbar's title bar moves the window from here, as it does from the title it replaces.
    override var mouseDownCanMoveWindow: Bool { true }

    func show(name: String, place: String, branch: String?) {
        self.name.stringValue = name
        self.place.stringValue = place
        chevron.isHidden = place.isEmpty
        self.place.isHidden = place.isEmpty
        self.branch.stringValue = branch ?? ""
        capsule.isHidden = branch == nil
        natural.constant = stack.fittingSize.width
        let parts = [capsule].filter { !$0.isHidden }.map { $0.fittingSize.width + Self.spacing }
        least.constant = min(natural.constant, Self.leastName + parts.reduce(0, +))
    }
}
