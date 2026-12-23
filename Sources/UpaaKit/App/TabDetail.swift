import Foundation

/// The tab list's second line (A3, 2) in two parts: lead, which the list shortens last (#235), and what comes after it.
struct TabDetail: Equatable {
    let lead: String
    let rest: String

    private static let separator = " · "

    /// While the tab waits to open a session from last time (#382): that it opens soon, and the session's folder.
    init(openingIn folder: String) {
        lead = String(localized: "Opens soon") + Self.separator
        rest = Chrome.place(folder)
    }

    /// The place, a folder or a branch, and the program in the focused pane. With Claude Code in the tab, what it is doing,
    /// with what it needs if it asks, and then the place: the program is not read for it then. A part that is empty is left
    /// out.
    init(place: String, program: @autoclosure () -> String, claude: ClaudeStatus?, need: ClaudeReport.Need?) {
        let doing: String? = switch claude {
        case .working?: String(localized: "Claude is working")
        case .asking?: TabbedWindow.asking(need)
        case .idle?: "Claude"
        case nil: nil
        }
        guard let doing else {
            lead = ""
            rest = [place, program()].filter { !$0.isEmpty }.joined(separator: Self.separator)
            return
        }
        lead = place.isEmpty ? doing : doing + Self.separator
        rest = place
    }
}
