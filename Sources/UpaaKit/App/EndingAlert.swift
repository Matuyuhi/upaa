import AppKit

/// Asks before what ends the programs that run in the panes: closing a pane, a tab or a window, quitting, and the restart
/// into a new version.
enum EndingAlert {
    /// Names the programs, with the button that ends them and Cancel.
    static func make(_ question: String, button: String, running: [String]) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = words(for: running)
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert
    }

    /// Which of the programs closing ends, in a sentence. The upaa command's sheet for closing a pane says it too.
    static func words(for running: [String]) -> String {
        let names = running.filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return names.isEmpty
            ? String(localized: "A program is running. Closing will end it.")
            : String(localized: "\(ListFormatter.localizedString(byJoining: names)) is running. Closing will end it.")
    }
}
