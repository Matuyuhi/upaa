# The fix for #676, tried before it gets a pull request of its own.
p = "Sources/UpaaKit/Terminal/Composition.swift"
s = open(p, encoding="utf8").read()
def replace(old, new):
    global s
    assert s.count(old) == 1, old
    s = s.replace(old, new)
replace('''    static let timeout: TimeInterval = 3
''', '''    static let timeout: TimeInterval = 3
    /// What the program would take the keys for that macOS's Japanese input converts with: Control-J (hiragana), Control-K
    /// (katakana) and Control-L (letters).
    private static let converting = ["\\n", "\\u{0B}", "\\u{0C}"]
''')
replace('''        if inserted.isEmpty, !key.hasControl, !(key.isLetter && key.isRepeat) {
''', '''        let isConverting = key.own.map(Self.converting.contains) ?? false
        if inserted.isEmpty, !key.hasControl || isConverting, !(key.isLetter && key.isRepeat) {
''')
open(p, "w", encoding="utf8").write(s)
