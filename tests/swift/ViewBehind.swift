import AppKit
@testable import UpaaKit

/// What is behind a box, as a pane is, which would type a key or a paste that the box passes on, and give a program the
/// buttons.
final class ViewBehind: NSView {
    /// How many of them got here.
    private(set) var got = 0
    override func keyDown(with event: NSEvent) { got += 1 }
    override func mouseDown(with event: NSEvent) { got += 1 }
    override func rightMouseDown(with event: NSEvent) { got += 1 }
    override func otherMouseDown(with event: NSEvent) { got += 1 }
    @objc func paste(_ sender: Any?) { got += 1 }
    @objc func pasteSelection(_ sender: Any?) { got += 1 }
}
