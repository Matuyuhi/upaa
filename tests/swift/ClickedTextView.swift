import AppKit
import XCTest

/// macOS's own text view with a text, to compare with what upaa does for the same clicks.
@MainActor
final class ClickedTextView {
    private static let font = NSFont.monospacedSystemFont(ofSize: 20, weight: .regular)
    /// Where it is does not matter, as it is never shown.
    private static let frame = NSRect(x: 0, y: 0, width: 600, height: 100)
    private let window: NSWindow
    private let view: NSTextView

    init(_ text: String) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: Self.frame, styleMask: [.titled], backing: .buffered, defer: false)
        view = NSTextView(frame: Self.frame)
        view.font = Self.font
        view.string = text
        window.contentView = view
        window.makeFirstResponder(view)
    }

    var selectedText: String { (view.string as NSString).substring(with: view.selectedRange()) }

    func selectAll() { view.selectAll(nil) }

    /// Before a click, as a press on selected text would drag the text away.
    func deselect() { view.setSelectedRange(NSRange(location: 0, length: 0)) }

    func click(_ click: MouseClick, at time: TimeInterval) throws {
        for number in 1...click.times {
            let down = try event(.leftMouseDown, at: click.from, of: click, number: number, time: time)
            // The view takes the rest from the queue while it handles the press.
            if let to = click.to { NSApp.postEvent(try event(.leftMouseDragged, at: to, of: click, number: number, time: time), atStart: false) }
            NSApp.postEvent(try event(.leftMouseUp, at: click.to ?? click.from, of: click, number: number, time: time), atStart: false)
            view.mouseDown(with: down)
        }
    }

    private func event(_ type: NSEvent.EventType, at column: CGFloat, of click: MouseClick, number: Int, time: TimeInterval) throws -> NSEvent {
        let above = view.string.components(separatedBy: "\n")[..<click.row].reduce(0) { $0 + ($1 as NSString).length + 1 }
        let first = view.firstRect(forCharacterRange: NSRange(location: above, length: 1), actualRange: nil)
        let place = window.convertPoint(fromScreen: NSPoint(x: first.minX + column * first.width, y: first.midY))
        return try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: place, modifierFlags: click.modifiers, timestamp: time, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: number, pressure: type == .leftMouseUp ? 0 : 1))
    }
}
