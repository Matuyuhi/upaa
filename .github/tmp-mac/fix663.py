# TEMPORARY: the fix of #663.
p = "Sources/UpaaKit/Terminal/Composition.swift"
s = open(p, encoding="utf8").read()
def swap(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)
swap("        guard key != nil else { return text }\n",
     "        // Any other text than the key's own was entered by IME, which composes no more, unless there is new marked text.\n"
     "        if !text.isEmpty, text != key?.own { mayCompose = false }\n        guard key != nil else { return text }\n")
swap("        // Any other text than the key's own was entered by IME, which composes no more, unless there is new marked text.\n"
     "        if isAnswered && isLeft || !inserted.isEmpty && !isOwn { mayCompose = false }\n",
     "        if isAnswered && isLeft { mayCompose = false }\n")
open(p, "w", encoding="utf8").write(s)
