import AppKit

/// TEMPORARY: tells on standard error what macOS does with the app's keyboard and input method, with the time (#687).
enum Note {
    private static let clock: DateFormatter = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss.SSS"
        return clock
    }()
    private static var observers: [Any] = []

    static func say(_ what: String) {
        FileHandle.standardError.write("EV \(clock.string(from: Date())) \(what)\n".data(using: .utf8)!)
    }

    static func watch() {
        let names: [(String, Notification.Name)] = [
            ("app active", NSApplication.didBecomeActiveNotification), ("app resigns", NSApplication.didResignActiveNotification),
            ("window key", NSWindow.didBecomeKeyNotification), ("window resigns key", NSWindow.didResignKeyNotification),
            ("input source", NSTextInputContext.keyboardSelectionDidChangeNotification)]
        for (what, name) in names {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                say("\(what) \(note.object.map { String(describing: type(of: $0)) } ?? "")")
            })
        }
        let pairs = [("activate", "note_activate"), ("deactivate", "note_deactivate"),
                     ("discardMarkedText", "note_discardMarkedText"), ("handleEvent:", "note_handleEvent:")]
        for (old, new) in pairs {
            guard let a = class_getInstanceMethod(NSTextInputContext.self, NSSelectorFromString(old)),
                  let b = class_getInstanceMethod(NSTextInputContext.self, NSSelectorFromString(new)) else { say("no \(old)"); continue }
            method_exchangeImplementations(a, b)
        }
    }

    static func calls() -> String {
        Thread.callStackSymbols.dropFirst(2).prefix(14).map {
            $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst().filter { !$0.hasPrefix("0x") }.joined(separator: " ")
        }.joined(separator: " < ")
    }
}

extension NSTextInputContext {
    @objc func note_activate() { Note.say("context activate: \(Note.calls())"); note_activate() }
    @objc func note_deactivate() { Note.say("context deactivate: \(Note.calls())"); note_deactivate() }
    @objc func note_discardMarkedText() { Note.say("context discard: \(Note.calls())"); note_discardMarkedText() }
    @objc func note_handleEvent(_ event: NSEvent) -> Bool {
        let began = Date()
        let taken = note_handleEvent(event)
        let what = event.type == .keyDown ? "key \(event.keyCode)" : "event \(event.type.rawValue)"
        if event.type == .keyDown || Date().timeIntervalSince(began) > 0.05 {
            Note.say("\(what) flags \(String(event.modifierFlags.rawValue, radix: 16)) taken \(taken) in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
        }
        return taken
    }
}
