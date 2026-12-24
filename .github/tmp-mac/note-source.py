# TEMPORARY: has the app say what macOS tells it of keys and of the input method, with the time.
import glob, re
n = 0
for p in glob.glob("Sources/UpaaKit/Terminal/TerminalView*.swift"):
    s = open(p, encoding="utf8").read()
    def log(what): return "        FileHandle.standardError.write(\"EV \\(String(format: \"%.2f\", ProcessInfo.processInfo.systemUptime)) " + what + "\\n\".data(using: .utf8)!)\n"
    for pattern, what in [
        (r"func insertText\(_ string: Any, replacementRange: NSRange\) \{\n", "insert \\(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)"),
        (r"func setMarkedText\(_ string: Any, selectedRange: NSRange, replacementRange: NSRange\) \{\n", "marked \\((string as? NSAttributedString)?.string ?? String(describing: string))"),
        (r"override func keyDown\(with event: NSEvent\) \{\n", "key \\(event.keyCode) \\((inputContext?.selectedKeyboardInputSource ?? \"none\").split(separator: \".\").last ?? \"\")")]:
        s, c = re.subn(pattern, lambda m: m.group(0) + log(what), s)
        n += c
    s, c = re.subn(r"(override func doCommand\(by selector: Selector\) \{)(.*)\}\n", lambda m: m.group(1) + "\n" + log("command \\(selector)") + "       " + m.group(2) + "\n    }\n", s)
    n += c
    open(p, "w", encoding="utf8").write(s)
print("noted", n)
