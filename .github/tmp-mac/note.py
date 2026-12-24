# TEMPORARY: has the app say what macOS tells it of the input method outside a key too.
import re
p = "Sources/UpaaKit/Terminal/TerminalView+TextInput.swift"
s = open(p, encoding="utf8").read()
s = s.replace("        unmarkText()\n", "        FileHandle.standardError.write(\"EV insertText \\(text)\\n\".data(using: .utf8)!)\n        unmarkText()\n", 1)
open(p, "w", encoding="utf8").write(s)
