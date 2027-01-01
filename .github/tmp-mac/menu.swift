import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
window.title = "probe"; window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for (name, label, title) in [("plain", false, false), ("label", true, false), ("title", false, true), ("both", true, true)] {
        let item = menu.addItem(withTitle: "Below \(name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.image = NSImage(size: NSSize(width: 20, height: 14), flipped: false) { $0.fill(); return true }
        if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
        if label { item.setAccessibilityLabel("Corner \(name)") }
        if title { item.setAccessibilityTitle("Corner \(name)") }
    }
    print("open"); fflush(stdout)
    menu.popUp(positioning: nil, at: NSPoint(x: 50, y: 250), in: window.contentView)
    print("closed"); exit(0)
}
app.run()
