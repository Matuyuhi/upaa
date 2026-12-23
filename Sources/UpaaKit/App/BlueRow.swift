import AppKit

/// A list's row whose selection stays blue like a menu's highlight, though the search field above the list, not the list,
/// has the keyboard: the font picker and the closed tabs.
final class BlueRow: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}
