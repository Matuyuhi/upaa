import AppKit

extension NSTableView {
    /// Moves the selection a row up or down for a search field's moveUp: or moveDown:, past those that cannot be
    /// chosen and stopping at the ends, and keeps it in view; false for any other command. The lists narrowed by typing: past sessions and fonts.
    func moveSelection(for selector: Selector) -> Bool {
        let step: Int
        switch selector {
        case #selector(NSResponder.moveUp(_:)): step = -1
        case #selector(NSResponder.moveDown(_:)): step = 1
        default: return false
        }
        // With none chosen, the first.
        let rows = selectedRow < 0 || step > 0 ? Array(selectedRow + 1 ..< max(numberOfRows, selectedRow + 1))
            : (0 ..< selectedRow).reversed()
        let row = rows.first { delegate?.tableView?(self, shouldSelectRow: $0) != false } ?? selectedRow
        guard row >= 0 else { return true }
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        scrollRowToVisible(row)
        return true
    }
}
