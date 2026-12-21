import AppKit

/// Sizes and colors of upaa's own views, from the design's mockup (M5: tabs, splits and search).
enum Chrome {
    static let footerHeight: CGFloat = 26
    /// The tab list's width when the window opens: the design's card (M5, 224) and its margin from the window's edge.
    static let tabPanelWidth: CGFloat = 232
    /// The right panel's narrowest width.
    static let sidePanelWidth: CGFloat = 340
    static let inactivePaneAlpha: CGFloat = 0.6
    /// A tab that opens a Claude Code session from last time, faded in the tab list and along the top until its turn
    /// comes (#382).
    static let openingTabAlpha: CGFloat = 0.45
    /// Type sizes outside the terminal (A3, 1): labels and notes, buttons and file names, tab names.
    static let smallText: CGFloat = 11
    static let text: CGFloat = 12
    static let largeText: CGFloat = 13
    /// The dot before a tab's name while it has output not seen yet.
    static let dotSize: CGFloat = 6
    /// The bell in the dot's place while a tab has a bell not seen yet (#270): a little larger, as the design draws it.
    static let bellSize: CGFloat = 9
    /// The space between a dot and the words beside it: a tab's name, or the header's "Claude is waiting".
    static let dotGap: CGFloat = 6
    /// A program's progress along the bottom of its tab (ProgressLine, #314): how thick the line is, how much of it
    /// the part that goes back and forth takes while the program gives no percentage, and how long one way takes.
    static let progressHeight: CGFloat = 2
    static let progressSegment = 0.3
    static let progressSweep: TimeInterval = 1
    /// A tab's close button, in the tab list and along the top.
    static let closeSize: CGFloat = 16
    /// The ✕ in a close button: a tab's in the tab list, and the right panel heading's. A tab along the top has a
    /// smaller one (TabStrip), as its name is smaller.
    static let closeSymbolSize: CGFloat = 10
    /// A right-panel row's corner (A3, 5), and how far a heading or note sits in from the rows' edges.
    static let rowRadius: CGFloat = 9
    static let noteInset: CGFloat = 6
    /// How far a panel's views sit in from its sides: the right panel's, and the usage under the tab list, so that
    /// their text lines up with the tab list's heading.
    static let sideInset: CGFloat = 8
    /// The selected row's faint shadow.
    static let pillShadow = (y: CGFloat(-1), radius: CGFloat(1.5), opacity: Float(0.12))
    /// How far the pointer goes with the button down before a press on a tab becomes a drag.
    static let dragDistance: CGFloat = 4
    /// One frame at 60 a second: a step of an animation upaa runs itself, or of the find bar's search.
    static let frameInterval: TimeInterval = 1.0 / 60
    /// The size a view starts with before its constraints size it. AppKit needs some size to lay it out first.
    static let startSize = NSSize(width: 600, height: 400)

    /// The selected file, and the selected tab in the tab list. In light mode the panel's glass comes out nearly white, so the design's white pill is lost on
    /// it; a faint gray stands in.
    static let pill = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.07) }
    /// A row under the pointer, and one held down, as AppKit's own buttons show them.
    static let hover = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.04) }
    static let pressed = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.11) }
    /// A line between two parts of a panel (A3, 7: line), as wide as the design draws it.
    static let line = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.12) }
    static let lineWidth: CGFloat = 0.5
    /// How long a row's change of color takes, and a progress line's fade.
    static let animation: TimeInterval = 0.2
    /// The design's orange: something in the config that could not be used, and a Claude Code waiting for the user
    /// (#233).
    static let warning = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 1, green: 0x9f / 255, blue: 0x0a / 255, alpha: 1)
            : NSColor(srgbRed: 0xc4 / 255, green: 0x55 / 255, blue: 0, alpha: 1)
    }
    /// Added and removed: the + and - in front of a diff line, and the lines' backgrounds.
    static let added = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 0x7c / 255, green: 0xcf / 255, blue: 0x7c / 255, alpha: 1)
            : NSColor(srgbRed: 0x1a / 255, green: 0x7f / 255, blue: 0x1a / 255, alpha: 1)
    }
    static let removed = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 1, green: 0x7b / 255, blue: 0x72 / 255, alpha: 1)
            : NSColor(srgbRed: 0xb3 / 255, green: 0x1d / 255, blue: 0x28 / 255, alpha: 1)
    }
    static let addedLine = NSColor(name: nil) {
        NSColor(srgbRed: 46 / 255, green: 160 / 255, blue: 67 / 255, alpha: $0.isDark ? 0.22 : 0.14)
    }
    static let removedLine = NSColor(name: nil) {
        NSColor(srgbRed: 248 / 255, green: 81 / 255, blue: 73 / 255, alpha: $0.isDark ? 0.2 : 0.13)
    }

    /// The right panel's rows inside its scroll view (A3, 5).
    private static let panelInsets = NSEdgeInsets(top: 12, left: 8, bottom: 8, right: 8)
    /// A scroll view of the right panel's rows, which scrolls up and down only. A flipped document view keeps the rows
    /// at the top.
    static func scroller(_ rows: NSStackView) -> NSScrollView {
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 0
        rows.edgeInsets = panelInsets
        let document = FlippedView()
        document.addSubview(rows)
        rows.pin(to: document)
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
        document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor).isActive = true
        document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor).isActive = true
        return scroll
    }

    /// A panel's first line: the label, and a button at the end that closes the panel, by default the right panel as the
    /// toolbar's panel button does.
    static func panelHeading(_ label: NSView, close action: Selector = #selector(TabbedWindow.togglePanel(_:))) -> NSView {
        let close = NSButton()
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: String(localized: "Close Panel"))?
            .withSymbolConfiguration(.init(pointSize: closeSymbolSize, weight: .semibold))
        close.action = action
        close.isBordered = false
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = String(localized: "Close Panel")
        return NSStackView(views: [label, NSView(), close])
    }

    /// A directory as shown, with ~ for home.
    static func place(_ directory: String) -> String {
        let home = NSHomeDirectory()
        return directory == home || directory.hasPrefix(home + "/") ? "~" + directory.dropFirst(home.count) : directory
    }

    /// Space that takes what a row leaves over, so that what follows it sits at the row's end.
    static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        return view
    }

    static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, mono: Bool = false,
                      color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = mono ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension NSColor {
    /// A color from 0xRRGGBB, as the config gives them.
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 0xff) / 255, green: CGFloat(rgb >> 8 & 0xff) / 255, blue: CGFloat(rgb & 0xff) / 255,
                  alpha: alpha)
    }

    /// The color as the config file writes it, #rrggbb.
    var configValue: String {
        let rgb = usingColorSpace(.sRGB) ?? self
        let byte = { (value: CGFloat) in Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

extension NSButton {
    /// Escape, as the key of a button that cancels or refuses. NSAlert gives it only to a button titled Cancel in English.
    static let escapeKey = "\u{1b}"
}

extension NSStackView {
    /// Adds the view as wide as the stack inside its insets, less inset on each side.
    func addFullWidth(_ view: NSView, inset: CGFloat = 0) {
        addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: widthAnchor, constant: -edgeInsets.left - edgeInsets.right - 2 * inset).isActive = true
    }
}

extension NSView {
    /// Pins the view to the edges of other (usually its superview), inset by the given amount.
    func pin(to other: NSView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -inset),
            topAnchor.constraint(equalTo: other.topAnchor, constant: inset),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -inset),
        ])
    }
}

/// A rounded rectangle of one color that follows light and dark mode.
final class Fill: NSView {
    var color: NSColor {
        didSet { needsDisplay = true }
    }
    /// A line around the fill, as wide as the design draws lines, or none.
    var edge: NSColor? {
        didSet { needsDisplay = true }
    }

    init(_ color: NSColor, cornerRadius: CGFloat = 0) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        // Called with this view's appearance current, so the color resolves for light or dark mode.
        // A change of color fades in; the layer of a view does not animate its own changes.
        guard let layer else { return }
        let new = color.cgColor
        if let old = layer.presentation()?.backgroundColor ?? layer.backgroundColor, old != new {
            let fade = CABasicAnimation(keyPath: "backgroundColor")
            fade.fromValue = old
            fade.duration = Chrome.animation
            layer.add(fade, forKey: "color")
        }
        layer.backgroundColor = new
        layer.borderColor = edge?.cgColor
        layer.borderWidth = edge == nil ? 0 : Chrome.lineWidth
    }
}

/// A program's progress as a thin line along the bottom of its tab (#314): filled as far as the program says it is
/// done, a short part that goes back and forth when it gives no percentage, red when it failed. Clear without one: it
/// fades in and out where it is on screen, and a tab's row built anew with a progress has its line at once.
final class ProgressLine: NSView {
    var progress: TerminalSession.Progress? {
        didSet {
            guard progress != oldValue else { return }
            needsDisplay = true
            let alpha: CGFloat = progress == nil ? 0 : 1
            guard window != nil else { return alphaValue = alpha }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = Chrome.animation
                animator().alphaValue = alpha
            }, completionHandler: { [weak self] in
                // What it showed last stays while it fades out.
                if let self, self.progress == nil { self.bar.removeAnimation(forKey: Self.sweepKey) }
            })
        }
    }

    private let bar = CALayer()
    private static let sweepKey = "sweep"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Chrome.progressHeight / 2
        layer?.masksToBounds = true
        layer?.addSublayer(bar)
        alphaValue = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The tab under the line takes the clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var wantsUpdateLayer: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    /// A layer loses its animation while its view is out of a window (the tabs moving between the list and the top).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsDisplay = true
    }

    override func updateLayer() {
        // Called with this view's appearance current, so the colors resolve for light or dark mode.
        guard let layer, let progress else { return }
        layer.backgroundColor = Chrome.pill.cgColor
        bar.backgroundColor = (progress.failed ? NSColor.systemRed : .controlAccentColor).cgColor
        let width = bounds.width * CGFloat(progress.done ?? Chrome.progressSegment)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.frame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        CATransaction.commit()
        bar.removeAnimation(forKey: Self.sweepKey)
        guard progress.done == nil else { return }
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = width / 2
        sweep.toValue = bounds.width - width / 2
        sweep.duration = Chrome.progressSweep
        sweep.autoreverses = true
        sweep.repeatCount = .infinity
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        bar.add(sweep, forKey: Self.sweepKey)
    }
}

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

/// The window's ground (design A3, after Arc): a base color with three soft spots of color, for light and dark mode,
/// under a card of the terminal's default background color. The config's background-gradient is how much of the
/// spots shows through the card, and background-opacity how much of what is behind the window the whole ground covers;
/// a fully opaque ground has no spots.
/// The ground is faded as one layer under the view's subviews, so the text over it keeps its own opacity.
final class Backdrop: NSView {
    /// Where each spot is (from the top left, as fractions of the window), how far it reaches, and its colors.
    private static let spots: [(x: CGFloat, y: CGFloat, reach: CGFloat, light: UInt32, dark: UInt32)] = [
        (0.18, 0.22, 0.52, 0xa5c8ff, 0x3b5bdb),
        (0.82, 0.30, 0.46, 0xd0bfff, 0x7048e8),
        (0.60, 0.90, 0.58, 0x99e9f2, 0x0b7285),
    ]
    private static let base = (light: UInt32(0xeef1f6), dark: UInt32(0x111827))

    /// The config the ground is drawn with, read each time it is drawn.
    private let config: () -> Config
    /// Holds the base color (its own), the spots and the card.
    private let ground = CALayer()
    private let layers = Backdrop.spots.map { _ in CAGradientLayer() }
    private let card = CALayer()

    init(frame: NSRect, config: @escaping () -> Config) {
        self.config = config
        super.init(frame: frame)
        wantsLayer = true
        for spot in layers {
            spot.type = .radial
            ground.addSublayer(spot)
        }
        ground.addSublayer(card)
        layer?.addSublayer(ground)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var wantsUpdateLayer: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ([ground, card] + layers).forEach { $0.frame = bounds }
        CATransaction.commit()
    }

    override func updateLayer() {
        let config = self.config()
        let dark = effectiveAppearance.isDark
        // A change fades in, as a Fill's does; the first colors do not.
        CATransaction.begin()
        CATransaction.setDisableActions(card.backgroundColor == nil)
        CATransaction.setAnimationDuration(Chrome.animation)
        ground.opacity = Float(config.backgroundOpacity)
        ground.backgroundColor = NSColor(rgb: dark ? Self.base.dark : Self.base.light).cgColor
        card.backgroundColor = NSColor(rgb: config.background(dark: dark), alpha: config.gradientShown ? 1 - config.backgroundGradient : 1).cgColor
        for (layer, spot) in zip(layers, Self.spots) {
            let color = NSColor(rgb: dark ? spot.dark : spot.light)
            layer.colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            // A layer's y runs up from the bottom. The radius is a fraction of the width and of the height.
            layer.startPoint = CGPoint(x: spot.x, y: 1 - spot.y)
            layer.endPoint = CGPoint(x: spot.x + spot.reach, y: 1 - spot.y + spot.reach)
        }
        CATransaction.commit()
        // The window's shadow follows what it shows, so it is made again for the new opacity.
        window?.invalidateShadow()
    }
}

/// A list's row whose selection stays gray, as a list's does while it does not have the keyboard: the settings'
/// sidebar and the tab list.
class GrayRow: NSTableRowView {
    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}

extension NSTableView {
    /// Moves the selection a row up or down for a search field's moveUp: or moveDown:, stopping at the ends, and keeps
    /// it in view; false for any other command. The lists narrowed by typing: past sessions and fonts.
    func moveSelection(for selector: Selector) -> Bool {
        let step: Int
        switch selector {
        case #selector(NSResponder.moveUp(_:)): step = -1
        case #selector(NSResponder.moveDown(_:)): step = 1
        default: return false
        }
        guard numberOfRows > 0 else { return true }
        let row = min(max(selectedRow + step, 0), numberOfRows - 1)
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        scrollRowToVisible(row)
        return true
    }
}
