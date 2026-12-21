import AppKit

/// A color for a tab's name or background (#302), chosen in the tab's menu or with `upaa color`: Finder's tag colors,
/// which follow light and dark mode. The background is a light tint of the color, a little stronger on the selected
/// tab, so that the glass still shows through.
enum TabColor: String, CaseIterable, Codable {
    case red, orange, yellow, green, blue, purple, gray

    var color: NSColor {
        switch self {
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .gray: return .systemGray
        }
    }

    /// As the menu names it.
    var name: String {
        switch self {
        case .red: return String(localized: "Red")
        case .orange: return String(localized: "Orange")
        case .yellow: return String(localized: "Yellow")
        case .green: return String(localized: "Green")
        case .blue: return String(localized: "Blue")
        case .purple: return String(localized: "Purple")
        case .gray: return String(localized: "Gray")
        }
    }

    /// How much of the label's color a name's color takes: darker in light mode and lighter in dark mode, so that a
    /// yellow name stays readable on the glass.
    private static let textMix: CGFloat = 0.35
    /// How opaque the background's tint is, in light and dark mode, on a tab and on the selected tab.
    private static let tintOpacity = (light: CGFloat(0.16), dark: CGFloat(0.24))
    private static let selectedTintOpacity = (light: CGFloat(0.28), dark: CGFloat(0.4))

    /// The color of a name.
    var textColor: NSColor {
        NSColor(name: nil) { appearance in
            var mixed = color
            appearance.performAsCurrentDrawingAppearance {
                if let own = color.usingColorSpace(.sRGB), let label = NSColor.labelColor.usingColorSpace(.sRGB) {
                    mixed = own.blended(withFraction: Self.textMix, of: label) ?? own
                }
            }
            return mixed
        }
    }

    /// The tint behind a tab.
    func tint(selected: Bool) -> NSColor {
        NSColor(name: nil) { appearance in
            let alpha = selected ? Self.selectedTintOpacity : Self.tintOpacity
            var tinted = color
            appearance.performAsCurrentDrawingAppearance {
                let opacity = appearance.isDark ? alpha.dark : alpha.light
                tinted = color.usingColorSpace(.sRGB)?.withAlphaComponent(opacity) ?? color
            }
            return tinted
        }
    }
}

/// A tab's colors: for its name and its background, each nil for none.
struct TabColors: Equatable, Codable {
    var text: TabColor?
    var background: TabColor?

    /// As the Claude Code sessions to reopen keep them in the defaults (AppDelegate.keepClaudeSessions): one entry for
    /// each color set, beside the session's own.
    private static let textKey = "text-color"
    private static let backgroundKey = "background-color"

    var entries: [String: String] {
        var entries: [String: String] = [:]
        entries[Self.textKey] = text?.rawValue
        entries[Self.backgroundKey] = background?.rawValue
        return entries
    }

    init(text: TabColor? = nil, background: TabColor? = nil) {
        self.text = text
        self.background = background
    }

    /// From those entries; none for an entry missing (one kept before the colors were) or not a color.
    init(entries: [String: String]) {
        self.init(text: entries[Self.textKey].flatMap(TabColor.init(rawValue:)),
                  background: entries[Self.backgroundKey].flatMap(TabColor.init(rawValue:)))
    }
}

/// A row of the tab menu's Tab Color: its label, a swatch for each color, the chosen one ringed, and one for none. A
/// swatch closes the menu as an item does.
final class SwatchRow: NSView {
    /// Sizes from the design: a swatch, the ring around the chosen one and the button that holds it; the label's width,
    /// so that the two rows' swatches line up, and the row's height and insets, as a menu item's.
    private static let swatch: CGFloat = 14
    private static let ringWidth: CGFloat = 1.5
    private static let button: CGFloat = 22
    private static let labelWidth: CGFloat = 84
    private static let height: CGFloat = 28
    private static let insets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 10)

    init(_ label: String, chosen: TabColor?, onPick: @escaping (TabColor?) -> Void) {
        super.init(frame: .zero)
        let title = Chrome.label(label, size: NSFont.menuFont(ofSize: 0).pointSize, color: .secondaryLabelColor)
        title.widthAnchor.constraint(equalToConstant: Self.labelWidth).isActive = true
        let choices: [TabColor?] = TabColor.allCases + [nil]
        let buttons = choices.map { color -> NSButton in
            let button = Swatch(color: color, chosen: color == chosen) { [weak self] in
                onPick(color)
                var menu = self?.enclosingMenuItem?.menu
                while let parent = menu?.supermenu { menu = parent }
                menu?.cancelTracking()
            }
            button.widthAnchor.constraint(equalToConstant: Self.button).isActive = true
            button.heightAnchor.constraint(equalToConstant: Self.button).isActive = true
            return button
        }
        let stack = NSStackView(views: [title] + buttons)
        stack.spacing = 0
        stack.edgeInsets = Self.insets
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        stack.pin(to: self)
        stack.heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        frame.size = stack.fittingSize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// One swatch: the color's circle, or a slashed circle for none, ringed while it is the one chosen.
    private final class Swatch: NSButton {
        private let onClick: () -> Void

        init(color: TabColor?, chosen: Bool, onClick: @escaping () -> Void) {
            self.onClick = onClick
            super.init(frame: .zero)
            isBordered = false
            imagePosition = .imageOnly
            // Drawn when shown, so the colors are the menu's light or dark ones.
            image = NSImage(size: NSSize(width: SwatchRow.button, height: SwatchRow.button), flipped: false) { rect in
                let size = SwatchRow.swatch
                if let color {
                    color.color.setFill()
                    let dot = NSRect(x: rect.midX - size / 2, y: rect.midY - size / 2, width: size, height: size)
                    NSBezierPath(ovalIn: dot).fill()
                } else if let gray = NSColor.secondaryLabelColor.usingColorSpace(.sRGB),
                          let symbol = NSImage(systemSymbolName: "circle.slash", accessibilityDescription: nil)?
                              .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
                                  .applying(NSImage.SymbolConfiguration(paletteColors: [gray]))) {
                    symbol.draw(in: NSRect(x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2,
                                           width: symbol.size.width, height: symbol.size.height))
                }
                if chosen {
                    let ring = NSBezierPath(ovalIn: rect.insetBy(dx: SwatchRow.ringWidth, dy: SwatchRow.ringWidth))
                    ring.lineWidth = SwatchRow.ringWidth
                    NSColor.secondaryLabelColor.setStroke()
                    ring.stroke()
                }
                return true
            }
            let name = color?.name ?? String(localized: "None")
            toolTip = name
            setAccessibilityLabel(name)
            setAccessibilityRole(.radioButton)
            setAccessibilityValue(chosen ? 1 : 0)
            target = self
            action = #selector(click)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        @objc private func click() { onClick() }
    }
}
