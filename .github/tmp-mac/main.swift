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

/// The least that takes text from an input method, as quick as upaa's view. "plain" answers what macOS asks about the text, as a
/// text view does; "bare" answers as upaa does.
final class Plain: NSView, NSTextInputClient {
    let bare: Bool
    private var text = NSMutableAttributedString(string: "1\n2\n3\n")
    private var marked = NSRange(location: NSNotFound, length: 0)
    private var selected = NSRange(location: 6, length: 0)

    init(frame: NSRect, bare: Bool) { self.bare = bare; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        Note.say("down \(event.keyCode) marked \(hasMarkedText())")
        interpretKeyEvents([event])
    }
    private func put(_ string: Any, _ replacement: NSRange) -> NSRange {
        let new = (string as? NSAttributedString) ?? NSAttributedString(string: string as! String)
        let old = hasMarkedText() ? marked : replacement.location == NSNotFound ? selected : replacement
        text.replaceCharacters(in: old, with: new)
        return NSRange(location: old.location, length: new.length)
    }
    func insertText(_ string: Any, replacementRange: NSRange) {
        Note.say("insert \(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)")
        let new = put(string, replacementRange)
        marked = NSRange(location: NSNotFound, length: 0)
        selected = NSRange(location: NSMaxRange(new), length: 0)
        try? text.string.write(toFile: ProcessInfo.processInfo.environment["FIELD_TEXT"]!, atomically: true, encoding: .utf8)
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        Note.say("marked \(((string as? NSAttributedString)?.string ?? String(describing: string)).debugDescription)")
        let new = put(string, replacementRange)
        marked = new.length == 0 ? NSRange(location: NSNotFound, length: 0) : new
        selected = NSRange(location: new.location + selectedRange.location, length: selectedRange.length)
    }
    func unmarkText() {
        Note.say("unmark, had \(hasMarkedText())")
        marked = NSRange(location: NSNotFound, length: 0)
    }
    func hasMarkedText() -> Bool { marked.location != NSNotFound }
    func markedRange() -> NSRange { bare && hasMarkedText() ? NSRange(location: 0, length: marked.length) : marked }
    func selectedRange() -> NSRange { bare ? NSRange(location: NSNotFound, length: 0) : selected }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        guard !bare, range.location <= text.length else { return nil }
        let part = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        actualRange?.pointee = part
        return text.attributedSubstring(from: part)
    }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [.underlineStyle] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        window!.convertToScreen(convert(NSRect(x: 20, y: 340, width: 14, height: 16), to: nil))
    }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    override func doCommand(by selector: Selector) {
        Note.say("command \(selector)")
        if selector == #selector(insertNewline(_:)) { insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0)) }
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
        let kind = ProcessInfo.processInfo.environment["FIELD_KIND"]
        if kind != "field" {
            let plain = Plain(frame: window.contentView!.bounds, bare: kind == "bare")
            plain.autoresizingMask = [.width, .height]
            window.contentView!.replaceSubview(scroll, with: plain)
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(plain)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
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
