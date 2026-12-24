// A window whose view logs what the input method gives it (setMarkedText, insertText, firstRect).
import AppKit
final class Log: NSView, NSTextInputClient {
    var marked = NSAttributedString()
    var sel = NSRange(location: 0, length: 0)
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) { print("key", e.keyCode); interpretKeyEvents([e]); fflush(stdout) }
    func insertText(_ s: Any, replacementRange: NSRange) { print("  insert", (s as? NSAttributedString)?.string ?? s, replacementRange); marked = NSAttributedString() }
    func setMarkedText(_ s: Any, selectedRange r: NSRange, replacementRange: NSRange) {
        marked = s as? NSAttributedString ?? NSAttributedString(string: s as? String ?? ""); sel = r
        var parts: [String] = []
        marked.enumerateAttributes(in: NSRange(location: 0, length: marked.length)) { a, range, _ in
            parts.append("[\((marked.string as NSString).substring(with: range)) " + a.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: ",") + "]")
        }
        print("  marked sel=\(r.location),\(r.length)", type(of: s), parts.joined())
    }
    func unmarkText() { print("  unmark"); marked = NSAttributedString() }
    func hasMarkedText() -> Bool { marked.length > 0 }
    func markedRange() -> NSRange { marked.length > 0 ? NSRange(location: 0, length: marked.length) : NSRange(location: NSNotFound, length: 0) }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func attributedSubstring(forProposedRange r: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { CommandLine.arguments.contains("none") ? [] : [.underlineStyle] }
    func firstRect(forCharacterRange r: NSRange, actualRange: NSRangePointer?) -> NSRect { print("  firstRect", r); return window!.convertToScreen(NSRect(x: 50, y: 100, width: 10, height: 20)) }
    func characterIndex(for p: NSPoint) -> Int { NSNotFound }
    override func doCommand(by s: Selector) { print("  command", s) }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
let v = Log(); w.contentView = v; w.makeKeyAndOrderFront(nil); w.makeFirstResponder(v)
app.activate(ignoringOtherApps: true)
app.run()
