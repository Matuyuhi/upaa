import AppKit

/// Temporary: what AppKit does, asked on the CI Mac.
final class Named: NSView {
    let name: String
    init(_ name: String) { self.name = name; super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 100)) }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { print("    \(name) becomes"); return true }
    override func resignFirstResponder() -> Bool { print("    \(name) resigns"); return true }
    override func viewWillMove(toWindow new: NSWindow?) { print("    \(name) moves to \(new == nil ? "no window" : "a window")") }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
print("language", Bundle.main.preferredLocalizations)
for title in ["Cancel", "キャンセル"] {
    let alert = NSAlert()
    alert.addButton(withTitle: "OK")
    let button = alert.addButton(withTitle: title)
    let atOnce = button.keyEquivalent
    alert.layout()
    print("key of", title, Array(atOnce.utf8), Array(button.keyEquivalent.utf8))
}
guard CommandLine.arguments.contains("views") else { exit(0) }

func split(_ views: NSView...) -> NSSplitView {
    let split = NSSplitView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    views.forEach(split.addArrangedSubview)
    return split
}

for inField in [false, true] {
    for (how, move) in [
        ("addSubview", { (view: NSView, root: NSView, _: NSSplitView) in root.addSubview(view) }),
        ("insertArrangedSubview", { view, _, other in other.insertArrangedSubview(view, at: 0) }),
        ("replaceSubview", { view, root, _ in root.replaceSubview(view.superview!, with: view) }),
        ("removed first", { view, root, _ in view.removeFromSuperview(); root.addSubview(view) }),
    ] as [(String, (NSView, NSView, NSSplitView) -> Void)] {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: window.contentLayoutRect), pane = Named("pane"), field = NSTextField(string: "ab")
        window.contentView = root
        pane.addSubview(field)
        let inner = split(pane, Named("other")), outer = split(Named("third"))
        root.addSubview(inner)
        root.addSubview(outer)
        window.makeFirstResponder(inField ? field : pane)
        print(how, inField ? "a field in the pane" : "the pane")
        move(pane, root, outer)
        let first = window.firstResponder
        let kept = inField ? field.currentEditor() != nil && first === field.currentEditor() : first === pane
        print("  keeps the keyboard:", kept, first.map { String(describing: type(of: $0)) } ?? "nil")
    }
}

// A window that closes under its sheet.
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
window.isReleasedWhenClosed = false
window.orderFront(nil)
let alert = NSAlert()
alert.addButton(withTitle: "OK")
alert.beginSheetModal(for: window) { print("  answered", $0.rawValue) }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))
print("sheet shows", alert.window.isVisible, window.attachedSheet != nil)
window.close()
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))
print("after close: sheet shows", alert.window.isVisible, "window", window.isVisible, "attached", window.attachedSheet != nil)
alert.buttons[0].performClick(nil)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
