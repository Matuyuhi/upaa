import AppKit

/// The selected text, for the Services menu.
extension TerminalView: NSServicesMenuRequestor {
    /// The selected text, for a service and for Copy.
    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(.string), let text = session.selectionText() else { return false }
        pboard.clearContents()
        return pboard.setString(text, forType: .string)
    }
}
