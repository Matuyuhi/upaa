import Foundation

/// A tab's colors: for its name and its background, each nil for none.
struct TabColors: Equatable, Codable {
    var text: TabColor?
    var background: TabColor?

    /// As the Claude Code sessions to reopen keep them in the defaults (AppDelegate.keepPanes): one entry for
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
