// TEMPORARY (#394): how an input method gives way to letters in a view that has the keyboard, and comes back.
import AppKit
import Carbon
func name(_ s: TISInputSource) -> String { Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(s, kTISPropertyInputSourceID)).takeUnretainedValue() as String }
func now() -> String { name(TISCopyCurrentKeyboardInputSource().takeRetainedValue()).replacingOccurrences(of: "com.apple.", with: "") }
func choose(_ wanted: String) {
    let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    for s in all.filter({ wanted.hasPrefix(name($0)) }).sorted(by: { name($0).count < name($1).count }) {
        let e = TISEnableInputSource(s); if name(s) == wanted { print("   choose", wanted, e, TISSelectInputSource(s)) }
    }
}
final class Field: NSView, NSTextInputClient {
    var marked = "", got = ""
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }
    override func doCommand(by selector: Selector) { got += "<\(selector)>" }
    func insertText(_ string: Any, replacementRange: NSRange) { marked = ""; got += (string as? String) ?? (string as! NSAttributedString).string }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) { marked = (string as? String) ?? (string as! NSAttributedString).string }
    func unmarkText() { marked = "" }
    func hasMarkedText() -> Bool { !marked.isEmpty }
    func markedRange() -> NSRange { marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count) }
    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect { window!.frame }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
}
let app = NSApplication.shared; app.setActivationPolicy(.regular)
app.finishLaunching()
let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
let field = Field(), other = Field(); let both = NSStackView(views: [field, other]); both.distribution = .fillEqually
for f in [field, other] { f.heightAnchor.constraint(equalToConstant: 180).isActive = true }
window.contentView = both; window.makeKeyAndOrderFront(nil); window.makeFirstResponder(field); app.activate(ignoringOtherApps: true)
func spin(_ s: Double = 0.7) { let end = Date(timeIntervalSinceNow: s); while Date() < end { if let e = app.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) { app.sendEvent(e) } } }
func say(_ what: String) { spin(); let f = window.firstResponder as! Field; print(what, "| source", now(), "| marked '\(f.marked)' got '\(f.got)'"); fflush(stdout) }
func press(_ codes: [CGKeyCode]) { for c in codes { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: down)!.post(tap: .cghidEventTap); spin(0.05) } }; spin(0.3) }
func reset() { choose("com.apple.keylayout.US"); spin(0.3); for f in [field, other] { f.got = ""; f.marked = ""; f.inputContext?.discardMarkedText(); f.inputContext?.allowedInputSourceLocales = nil }; window.makeFirstResponder(field); choose("com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese"); spin(0.7) }
let ka: [CGKeyCode] = [40, 0]
spin(1.5); print("active", app.isActive, "key", window.isKeyWindow, "context", field.inputContext === NSTextInputContext.current)
let roman = [NSAllRomanInputSourcesLocaleIdentifier]
print("== 1 set while it has the keyboard, nothing composed"); reset(); say("before"); field.inputContext!.allowedInputSourceLocales = roman; say("set"); press(ka); say("typed ka"); field.inputContext!.allowedInputSourceLocales = nil; say("nil"); press(ka); say("typed ka")
print("== 2 the same, while composing"); reset(); press(ka); say("typed ka"); field.inputContext!.allowedInputSourceLocales = roman; say("set"); press(ka); say("typed ka"); field.inputContext!.allowedInputSourceLocales = nil; say("nil"); press(ka); say("typed ka")
print("== 3 with deactivate and activate"); reset(); press(ka); say("typed ka"); let c = field.inputContext!; c.deactivate(); c.allowedInputSourceLocales = roman; c.activate(); say("set"); press(ka); say("typed ka"); c.deactivate(); c.allowedInputSourceLocales = nil; c.activate(); say("nil"); press(ka); say("typed ka")
print("== 4 the keyboard goes to the other view and back while set"); reset(); field.inputContext!.allowedInputSourceLocales = roman; say("set"); window.makeFirstResponder(other); say("other"); press(ka); say("other typed ka"); window.makeFirstResponder(field); say("back"); field.inputContext!.allowedInputSourceLocales = nil; say("nil")
print("== 5 TSM's property on the active document"); reset(); press(ka); say("typed ka")
var sources: CFArray? = TISCreateASCIICapableInputSourceList().takeRetainedValue()
print("set", withUnsafePointer(to: &sources) { TSMSetDocumentProperty(nil, OSType(kTSMDocumentEnabledInputSourcesPropertyTag), UInt32(MemoryLayout<CFArray?>.size), UnsafeRawPointer($0)) }); say("set"); press(ka); say("typed ka")
print("removed", TSMRemoveDocumentProperty(nil, OSType(kTSMDocumentEnabledInputSourcesPropertyTag))); say("removed"); press(ka); say("typed ka")
choose("com.apple.keylayout.US"); spin(0.3)
