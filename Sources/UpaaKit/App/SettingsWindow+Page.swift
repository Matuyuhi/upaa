import AppKit

/// The pages of the Settings window.
extension SettingsWindow {
    /// A page: its name and symbol in the sidebar, and the config keys it sets, whose unreadable lines show at its top.
    enum Page: Int, CaseIterable {
        case general, font, colors, window, links

        var name: String {
            switch self {
            case .general: return String(localized: "General")
            case .font: return String(localized: "Font")
            case .colors: return String(localized: "Colors")
            case .window: return String(localized: "Window")
            case .links: return String(localized: "Links")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .font: return "textformat"
            case .colors: return "paintpalette"
            case .window: return "macwindow"
            case .links: return "link"
            }
        }

        var keys: Set<String> {
            switch self {
            case .general:
                return ["language", "appearance", "mascot", "mascot-chime", "notifications", "notify-on-command-finish",
                        "macos-auto-secure-input", "ssh-key-warning",
                        "changes-panel", "links-panel", "usage-panel", "claude", "claude-keep-awake", "claude-output-button",
                        "auto-update", "closed-tab-retention", "editor"]
            case .font: return ["font-family", "font-size"]
            case .colors: return ["foreground", "background", "palette", "background-opacity", "background-gradient"]
            case .window: return ["window-width", "window-height", "tabs-by-project"]
            case .links: return [Config.trustedDomainKey]
            }
        }

        /// The page whose top shows a problem with the key. Lines with no key, or one upaa does not know, go to General.
        static func of(_ key: String) -> Page { allCases.first { $0.keys.contains(key) } ?? .general }
    }
}
