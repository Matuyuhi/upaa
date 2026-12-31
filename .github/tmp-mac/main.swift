import AppKit

/// TEMPORARY: a window with nothing but AppKit's own text view, to compare with upaa (#687). $FIELD_TEXT gets the text once
/// nothing is composed.
final class Field: NSTextView {
    override func keyDown(with event: NSEvent) {
        Note.say("down \(event.keyCode) marked \(hasMarkedText())")
        super.keyDown(with: event)
    }
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        Note.say("marked \(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)")
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }
    override func insertText(_ string: Any, replacementRange: NSRange) {
        Note.say("insert \(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)")
        super.insertText(string, replacementRange: replacementRange)
        keep()
    }
    override func unmarkText() {
        Note.say("unmark, had \(hasMarkedText())")
        super.unmarkText()
        keep()
    }
    override func doCommand(by selector: Selector) {
        Note.say("command \(selector)")
        super.doCommand(by: selector)
        keep()
    }
    private func keep() {
        guard !hasMarkedText() else { return }
        try? string.write(toFile: ProcessInfo.processInfo.environment["FIELD_TEXT"]!, atomically: true, encoding: .utf8)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        Note.watch()
        window = NSWindow(contentRect: NSRect(x: 60, y: 300, width: 420, height: 440),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "field"
        let scroll = NSScrollView(frame: window.contentView!.bounds)
        scroll.autoresizingMask = [.width, .height]
        let field = Field(frame: scroll.bounds)
        field.autoresizingMask = .width
        field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        field.string = "1\n2\n3\n"
        scroll.documentView = field
        window.contentView!.addSubview(scroll)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
        NSApp.activate(ignoringOtherApps: true)
        try? Data().write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["FIELD_TEXT"]! + ".ready"))
    }
}

let delegate = Delegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
