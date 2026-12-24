# TEMPORARY: the fix of #663.
p = "Sources/UpaaKit/Terminal/Composition.swift"
s = open(p, encoding="utf8").read()
old = "        guard key != nil else { return text }\n"
assert s.count(old) == 1
s = s.replace(old, "        guard key != nil else {\n            mayCompose = false\n            return text\n        }\n")
open(p, "w", encoding="utf8").write(s)
