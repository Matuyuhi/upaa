import AppKit

extension NSView {
    /// The words of the labels in it, in the views' order.
    var words: [String] {
        subviews.flatMap { ($0 as? NSTextField).map { [$0.stringValue] } ?? $0.words }
    }
}
