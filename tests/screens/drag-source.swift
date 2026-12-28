// Another app for drop-text.sh: a window in front of all others, at the place on the screen given as x and y, from which
// the text in the file given after them is dragged, read again each time. It says on standard output that it is there.
import AppKit

final class Source: NSView, NSDraggingSource {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let text = try? String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8) else { return }
        let item = NSDraggingItem(pasteboardWriter: text as NSString)
        item.setDraggingFrame(bounds, contents: NSImage(systemSymbolName: "doc", accessibilityDescription: nil))
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let size = NSSize(width: 120, height: 120)
let top = NSScreen.screens[0].frame.maxY - Double(CommandLine.arguments[2])!
let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: Double(CommandLine.arguments[1])!, y: top - size.height), size: size),
                      styleMask: .borderless, backing: .buffered, defer: false)
window.backgroundColor = .systemBlue
window.contentView = Source()
window.makeKeyAndOrderFront(nil)
DispatchQueue.main.async {
    app.activate(ignoringOtherApps: true)
    print("ready")
    fflush(stdout)
}
app.run()
