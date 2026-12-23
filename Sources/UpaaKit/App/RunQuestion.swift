import AppKit

/// The question before a program or script opened with upaa runs in a new tab (#252). Return runs it, except a file that
/// came from the internet: there Return cancels, as Escape does, so a key pressed without reading runs nothing.
struct RunQuestion {
    let alert: NSAlert
    private let cancelsOnReturn: Bool

    init(path: String, cameFromTheInternet: Bool) {
        cancelsOnReturn = cameFromTheInternet
        alert = NSAlert()
        alert.messageText = String(localized: "Run “\(TypedText.visible((path as NSString).lastPathComponent))” in a new tab?")
        alert.informativeText = TypedText.visible(path)
        if cameFromTheInternet {
            alert.informativeText += "\n\n" + String(localized: "This file came from the internet.")
        }
        let titles = [String(localized: "Run"), String(localized: "Cancel")]
        for title in cancelsOnReturn ? titles.reversed() : titles { alert.addButton(withTitle: title) }
        // Return presses the first button, but NSAlert's key for one titled Cancel is Escape.
        if cancelsOnReturn { alert.buttons.first?.keyEquivalent = "\r" }
    }

    /// Asks, and returns whether the file may run.
    func ask() -> Bool {
        let releaseEscape: () -> Void = cancelsOnReturn ? alert.pressFirstButtonOnEscape() : {}
        defer { releaseEscape() }
        return runs(after: alert.runModal())
    }

    func runs(after answer: NSApplication.ModalResponse) -> Bool {
        answer == (cancelsOnReturn ? .alertSecondButtonReturn : .alertFirstButtonReturn)
    }
}
