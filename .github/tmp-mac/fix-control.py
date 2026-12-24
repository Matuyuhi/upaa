# TEMPORARY: a Control key that the input method takes silently stays with it.
p = "Sources/UpaaKit/Terminal/Composition.swift"
s = open(p, encoding="utf8").read()
def swap(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)
swap("        if inserted.isEmpty, !key.hasControl, !(key.isLetter && key.isRepeat) {\n", "        if inserted.isEmpty, !(key.isLetter && key.isRepeat) {\n")
swap("            if mayCompose { return .inputMethod(enters: \"\") }\n", "            if mayCompose, isAnswered || !key.hasControl { return .inputMethod(enters: \"\") }\n")
open(p, "w", encoding="utf8").write(s)
