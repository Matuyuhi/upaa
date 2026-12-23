import AppKit

extension NSAlert {
    /// Has Escape, and Command-period, which means the same on a Mac, press the first button, the default one, while the
    /// alert shows: NSAlert does so only for a button titled Cancel, and not once that has another key. Call what it returns
    /// once the alert is answered.
    func pressFirstButtonOnEscape() -> () -> Void {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
            let key = event.charactersIgnoringModifiers
            let cancels = key == NSButton.escapeKey || key == "." && event.modifierFlags.contains(.command)
            guard cancels, event.window === window else { return event }
            buttons.first?.performClick(nil)
            return nil
        }
        return { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}
