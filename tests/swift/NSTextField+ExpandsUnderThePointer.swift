import AppKit

extension NSTextField {
    /// Whether all of its text shows while the pointer is on it: AppKit asks the label's cell for the frame to show it
    /// in, which is empty when nothing is cut short.
    var expandsUnderThePointer: Bool {
        allowsExpansionToolTips && cell.map { !$0.expansionFrame(withFrame: bounds, in: self).isEmpty } == true
    }
}
