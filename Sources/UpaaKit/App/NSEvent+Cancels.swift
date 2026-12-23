import AppKit

extension NSEvent {
    /// Whether the key pressed is Escape, or Command-period, which means the same on a Mac.
    var cancels: Bool {
        let key = charactersIgnoringModifiers
        return key == NSButton.escapeKey || key == "." && modifierFlags.contains(.command)
    }
}
