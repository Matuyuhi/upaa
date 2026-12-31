// TEMPORARY: what macOS tells a view of each key while it shows composed text that no input method has, with the plain layout.
import AppKit
final class Probe: NSView, NSTextInputClient {
    var marked = "", said: [String] = []
    override var acceptsFirstResponder: Bool { true }
    func insertText(_ s: Any, replacementRange: NSRange) { said.append("insert \(String(describing: s).debugDescription)"); marked = "" }
    override func doCommand(by selector: Selector) { said.append("leaves \(selector)") }
    func setMarkedText(_ s: Any, selectedRange: NSRange, replacementRange: NSRange) { said.append("marked \(String(describing: s).debugDescription)"); marked = String(describing: s) }
    func unmarkText() { said.append("unmark"); marked = "" }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func markedRange() -> NSRange { marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count) }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func attributedSubstring(forProposedRange r: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [.underlineStyle] }
    func firstRect(forCharacterRange r: NSRange, actualRange: NSRangePointer?) -> NSRect { .zero }
    func characterIndex(for p: NSPoint) -> Int { NSNotFound }
}
_ = NSApplication.shared
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
let view = Probe(); window.contentView = view; window.makeFirstResponder(view)
let keys: [(String, UInt16, String)] = [("space", 49, " "), ("return", 36, "\r"), ("escape", 53, "\u{1B}"), ("delete", 51, "\u{7F}"), ("down", 125, "\u{F701}"), ("tab", 48, "\t"), ("a", 0, "a")]
for (name, code, characters) in keys { for text in ["きょうは", ""] {
    view.marked = text; view.said = []
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    view.interpretKeyEvents([event])
    print("PROBE \(name) \(text.isEmpty ? "nothing composed" : "composed"): \(view.said) own \(String(describing: event.characters(byApplyingModifiers: [])?.debugDescription)) left \(view.marked)")
} }
