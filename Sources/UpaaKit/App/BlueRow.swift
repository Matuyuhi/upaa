import AppKit

/// A list's row whose selection stays blue like a menu's highlight, though the search field above the list, not the list,
/// has the keyboard: the font picker, the closed tabs and the past sessions (FoundRow).
class BlueRow: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}
