import AppKit

/// The question when a program in a pane asks for the clipboard (OSC 52, as Neovim's "+p does on the far side of ssh,
/// #318), naming the program's tab, which may not be the one shown, with the text in a box, and copied files one to a line
/// (#690). Return and Escape give the program an empty clipboard, since the question may come up while the user types. So
/// does the question once its time is up (#356): the program stops waiting, and an answer after that would be typed into
/// whatever reads the pane by then.
struct ClipboardQuestion {
    /// How long it stays up before it closes by itself: less than the 10 seconds Neovim waits for the answer, with room
    /// for the answer to cross ssh.
    private static let time: TimeInterval = 8

    let alert: NSAlert
    private let text: String

    /// files are the paths that the text is made of, when files were copied.
    init(tab: String, text: String, files: [String] = []) {
        self.text = text
        alert = NSAlert()
        alert.messageText = String(localized: "Let the program read the clipboard?")
        alert.informativeText = String(localized: "The program in “\(tab)” asks for what the clipboard holds now.")
        alert.accessoryView = TypedLinesView(files.isEmpty ? TypedLines(text, marksNewlines: false) : TypedLines(files: files))
        alert.addButton(withTitle: String(localized: "Don't Let It Read"))
        alert.addButton(withTitle: String(localized: "Let It Read"))
    }

    /// Asks on the window. answered gets what the program may read: the text, or nil for an empty clipboard.
    func ask(on window: NSWindow, answered: @escaping (String?) -> Void) {
        let releaseEscape = alert.pressFirstButtonOnEscape()
        alert.beginSheetModal(for: window) { [text] response in
            releaseEscape()
            answered(response == .alertSecondButtonReturn ? text : nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.time) { [alert] in
            alert.window.sheetParent?.endSheet(alert.window, returnCode: .cancel)
        }
    }
}
