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
