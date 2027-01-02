import AppKit

/// Sizes and colors of upaa's own views, from the design's mockup (M5: tabs, splits and search).
enum Chrome {
    static let footerHeight: CGFloat = 34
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
    /// smaller one (TabStripTab), as its name is smaller.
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
    /// (#233). core/src/term/session/warning.zig has the same for a line in the terminal.
    static let warning = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 1, green: 0x9f / 255, blue: 0x0a / 255, alpha: 1)
            : NSColor(srgbRed: 0xc4 / 255, green: 0x55 / 255, blue: 0, alpha: 1)
    }
    private static let lightGreen = NSColor(srgbRed: 0x1a / 255, green: 0x7f / 255, blue: 0x1a / 255, alpha: 1)
    private static let lightRed = NSColor(srgbRed: 0xb3 / 255, green: 0x1d / 255, blue: 0x28 / 255, alpha: 1)
    /// Added and removed: the + and - in front of a diff line, and the lines' backgrounds.
    static let added = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 0x7c / 255, green: 0xcf / 255, blue: 0x7c / 255, alpha: 1)
            : lightGreen
    }
    static let removed = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 1, green: 0x7b / 255, blue: 0x72 / 255, alpha: 1)
            : lightRed
    }
    /// The mark of a command that succeeded or failed, under a white check or cross: in dark mode darker than added's
    /// and removed's, so that the white shows on them.
    static let succeeded = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 0x3f / 255, green: 0x9a / 255, blue: 0x4a / 255, alpha: 1) : lightGreen
    }
    static let failed = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 0xd9 / 255, green: 0x54 / 255, blue: 0x4c / 255, alpha: 1) : lightRed
    }
    /// CI that is running, and a merged pull request, in the links panel (#490).
    static let running = NSColor(name: nil) { NSColor(rgb: $0.isDark ? 0x0a84ff : 0x0a64d6) }
    static let merged = NSColor(name: nil) { NSColor(rgb: $0.isDark ? 0xc297ff : 0x7a3fc4) }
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

    /// expands: under the pointer, it shows whole while it is cut short (ExpandingLabel).
    static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, mono: Bool = false,
                      color: NSColor = .labelColor, expands: Bool = false) -> NSTextField {
        let label: NSTextField = expands ? ExpandingLabel(labelWithString: text) : NSTextField(labelWithString: text)
        label.allowsExpansionToolTips = expands
        label.font = mono ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}
