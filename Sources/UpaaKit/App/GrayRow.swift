import AppKit

/// A list's row whose selection stays gray, as a list's does while it does not have the keyboard: the settings'
/// sidebar and the tab list.
class GrayRow: NSTableRowView {
    override var isEmphasized: Bool {
        get { false }
        set {}
    }
}
