import AppKit

/// A row of the right panel, for PanelRows.
struct PanelRow<Key> {
    /// All that its view is made from, so that a view of an equal key can stay.
    let key: Key
    /// The space on each side, and over it.
    var inset: CGFloat = 0
    var top: CGFloat = 0
    let make: () -> NSView
}
