# TEMPORARY: has upaa say what it keeps as the input source before a question, what macOS answers when it is put back, and
# every change of the input source it hears of (#723).
p = "Sources/UpaaKit/App/SecureInput.swift"
s = open(p, encoding="utf8").read()
def rep(a, b):
    global s
    assert s.count(a) == 1, a
    s = s.replace(a, b)
rep("    @objc func toggle(_ sender: Any?) {", '''    static func id(_ source: TISInputSource?) -> String {
        guard let source, let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "none" }
        return String((Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String).split(separator: ".").last ?? "?")
    }
    static func note(_ text: String) {
        let now = id(TISCopyCurrentKeyboardInputSource().takeRetainedValue())
        FileHandle.standardError.write(Data("EV \\(String(format: "%.3f", ProcessInfo.processInfo.systemUptime)) \\(text) | now \\(now) active=\\(NSApp.isActive)\\n".utf8))
    }
    @objc private func heard(_ note: Notification) { Self.note("heard \\(note.name.rawValue)") }

    @objc func toggle(_ sender: Any?) {''')
rep("        look()\n    }\n\n    static func id", '''        look()
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSApplication.willResignActiveNotification, NSTextInputContext.keyboardSelectionDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(heard), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(heard), name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    static func id''')
rep("            pane.sourceBefore = TISCopyCurrentKeyboardInputSource().takeRetainedValue()\n", '''            pane.sourceBefore = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
            Self.note("KEPT \\(Self.id(pane.sourceBefore)) context \\(pane.inputContext?.selectedKeyboardInputSource ?? "none")")
''')
rep("[NSAllRomanInputSourcesLocaleIdentifier]\n", "[NSAllRomanInputSourcesLocaleIdentifier]\n            Self.note(\"only letters allowed\")\n")
rep("            TISSelectInputSource(pane.sourceBefore)\n", '''            Self.note("all allowed")
            let status = TISSelectInputSource(pane.sourceBefore)
            Self.note("PUT BACK \\(Self.id(pane.sourceBefore)) status \\(status)")
            for wait in [0.05, 0.3, 1] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { Self.note("  \\(wait) s after putting it back") } }
''')
open(p, "w", encoding="utf8").write(s)
print("noted")
