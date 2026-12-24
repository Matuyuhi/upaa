# TEMPORARY: has the app say the marked text and the part of it that is converted, in bytes.
p = "Sources/UpaaKit/Terminal/TerminalView+TextInput.swift"
s = open(p, encoding="utf8").read()
old = "        markedText = MarkedText(string, selected: selectedRange)\n"
assert s.count(old) == 1
s = s.replace(old, old + "        FileHandle.standardError.write(\"EV marked \\(markedText.text) \\(markedText.selected)\\n\".data(using: .utf8)!)\n")
open(p, "w", encoding="utf8").write(s)
