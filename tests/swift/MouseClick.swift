import AppKit

/// A press at a column of a line of text, a drag if it ends at another, and the release. Columns have fractions: 0.5 is the
/// middle of the first.
struct MouseClick {
    let from: CGFloat
    var to: CGFloat?
    var row = 0
    var modifiers: NSEvent.ModifierFlags = []
    /// 2 for a double click.
    var times = 1
}
