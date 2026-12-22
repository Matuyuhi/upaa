import AppKit

extension NSAlert {
    /// Has Escape press the first button, the default one, while the alert shows: NSAlert does so only for a button titled
    /// Cancel. Call what it returns once the alert is answered.
    func pressFirstButtonOnEscape() -> () -> Void {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] event in
            guard event.window === window, event.charactersIgnoringModifiers == NSButton.escapeKey else { return event }
            buttons.first?.performClick(nil)
            return nil
        }
        return { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}
