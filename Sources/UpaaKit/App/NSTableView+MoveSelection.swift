import AppKit

extension NSTableView {
    /// Moves the selection a row up or down for a search field's moveUp: or moveDown:, stopping at the ends, and keeps
    /// it in view; false for any other command. The lists narrowed by typing: past sessions and fonts.
    func moveSelection(for selector: Selector) -> Bool {
        let step: Int
        switch selector {
        case #selector(NSResponder.moveUp(_:)): step = -1
        case #selector(NSResponder.moveDown(_:)): step = 1
        default: return false
        }
        guard numberOfRows > 0 else { return true }
        let row = min(max(selectedRow + step, 0), numberOfRows - 1)
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        scrollRowToVisible(row)
        return true
    }
}
