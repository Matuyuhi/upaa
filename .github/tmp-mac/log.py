# TEMPORARY: has the app say what its keys and the input method do.
def edit(path, pairs):
    text = open(path, encoding="utf8").read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, old, text.count(old))
        text = text.replace(old, new)
    open(path, "w", encoding="utf8").write(text)
edit("Sources/UpaaKit/Terminal/TerminalView.swift", [
    ("    override func keyDown(with event: NSEvent) {\n",
     "    override func keyDown(with event: NSEvent) {\n        note(\"key \\(event.keyCode) marked=\\(hasMarkedText()) mods=\\(event.modifierFlags.rawValue >> 17 & 15)\")\n        defer { note(\"key \\(event.keyCode) done marked=\\(hasMarkedText())\") }\n"),
    ("            text = insertedText ?? \"\"\n",
     "            text = insertedText ?? \"\"\n            note(\"interpreted text=\\(text) characters=\\(event.characters ?? \"none\") own=\\(event.characters(byApplyingModifiers: event.modifierFlags) ?? \"none\") dropped=\\((wasComposing || hasMarkedText()) && !hasMarkedText() && text == event.characters(byApplyingModifiers: event.modifierFlags)) nil=\\(insertedText == nil)\")\n"),
    ("    override func doCommand(by selector: Selector) {",
     "    override func doCommand(by selector: Selector) { note(\"doCommand \\(selector) inKey=\\(insertedText != nil) current=\\(NSApp.currentEvent.map { $0.type == .keyDown ? \"\\($0.keyCode)\" : \"type \\($0.type.rawValue)\" } ?? \"nil\")\");"),
    ("        session.key(\n            code: event.keyCode,\n",
     "        note(\"to the program key \\(event.keyCode) text=\\(Self.printable(text) ?? \"nil\")\")\n        session.key(\n            code: event.keyCode,\n"),
])
path = "Sources/UpaaKit/Terminal/TerminalView+TextInput.swift"
edit(path, [
    ("    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {\n",
     "    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {\n        note(\"setMarkedText \\((string as? NSAttributedString)?.string ?? (string as? String) ?? \"?\") inKey=\\(insertedText != nil)\")\n"),
    ("    func unmarkText() {\n", "    func unmarkText() {\n        note(\"unmarkText\")\n"),
    ("        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? \"\"\n",
     "        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? \"\"\n        note(\"insertText \\(text) inKey=\\(insertedText != nil)\")\n"),
])
open(path, "a", encoding="utf8").write('''
func note(_ what: String) {
    let t = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)
    FileHandle.standardError.write("EV \\(String(format: "%.6f", t)) \\(what)\\n".data(using: .utf8)!)
}
''')
