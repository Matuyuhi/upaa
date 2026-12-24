# TEMPORARY: has the app say what it sees on the clipboard when Paste is off or pastes nothing.
import sys
def edit(path, pairs):
    text = open(path, encoding="utf8").read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    open(path, "w", encoding="utf8").write(text)
view = "Sources/UpaaKit/Terminal/TerminalView.swift"
if sys.argv[1] == "gray":
    edit(view, [("{ return NSPasteboard.general.canPaste }",
                 "{\n            let on = NSPasteboard.general.canPaste\n            if !on { note(\"Paste is off\") }\n            return on\n        }")])
edit("Sources/UpaaKit/Terminal/TerminalView+Paste.swift", [
    ("guard let text = NSPasteboard.general.pastedText else { return }",
     "guard let text = NSPasteboard.general.pastedText else { return note(\"nothing to paste\") }")])
edit(view, [("    override func keyDown(with event: NSEvent) {\n",
             "    override func keyDown(with event: NSEvent) {\n        if event.keyCode == 9 { note(\"key 9 in the pane\") }\n")])
open(view, "a", encoding="utf8").write('''
@MainActor func note(_ what: String) {
    let from = Date(), board = NSPasteboard.general
    func state() -> String {
        "count=\\(board.changeCount) types=\\(board.types?.map(\\.rawValue) ?? []) file=\\(board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])) pasted=\\(board.pastedText?.prefix(20) ?? "nil")"
    }
    var line = "NOTE \\(what): \\(state())"
    for wait in [0.01, 0.1, 0.5] {
        Thread.sleep(forTimeInterval: wait)
        line += "\\nNOTE   after \\(Int(Date().timeIntervalSince(from) * 1000)) ms: \\(state())"
    }
    FileHandle.standardError.write((line + "\\n").data(using: .utf8)!)
}
''')
