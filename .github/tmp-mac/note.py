# TEMPORARY: has upaa tell what Note.swift and these places see (#687).
import shutil
shutil.copy(".github/tmp-mac/Note.swift.txt", "Sources/UpaaKit/App/Note.swift")
def put(path, after, line):
    s = open(path, encoding="utf8").read()
    assert s.count(after) == 1, (path, after, s.count(after))
    open(path, "w", encoding="utf8").write(s.replace(after, after + line))
t = "Sources/UpaaKit/Terminal/"
put(t + "TerminalView+TextInput.swift", "func insertText(_ string: Any, replacementRange: NSRange) {\n",
    '        Note.say("insert \\(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)")\n')
put(t + "TerminalView+TextInput.swift", "func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {\n",
    '        Note.say("marked \\(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)")\n')
put(t + "TerminalView+TextInput.swift", "    func unmarkText() {\n", '        Note.say("unmark, had \\(hasMarkedText())")\n')
put(t + "TerminalSession.swift", "    func write(_ text: String) {\n", '        Note.say("write \\(text.debugDescription)")\n')
put("Sources/UpaaKit/App/AppDelegate.swift", "    func applicationDidFinishLaunching(_ notification: Notification) {\n", "        Note.watch()\n")
put(t + "TerminalView.swift", "    override func keyDown(with event: NSEvent) {\n", '        Note.say("down \\(event.keyCode) marked \\(hasMarkedText())")\n')
p = t + "TerminalView.swift"
s = open(p, encoding="utf8").read()
a = "override func doCommand(by selector: Selector) { composition.leave() }"
assert s.count(a) == 1
open(p, "w", encoding="utf8").write(s.replace(a, 'override func doCommand(by selector: Selector) { Note.say("leaves \\(selector)"); composition.leave() }'))
