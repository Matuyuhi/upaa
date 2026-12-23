import AppKit
import XCTest

extension NSView {
    /// The label with the text among the views in it.
    func label(_ text: String) throws -> NSTextField {
        func labels(in view: NSView) -> [NSTextField] {
            view.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? labels(in: $0) }
        }
        return try XCTUnwrap(labels(in: self).first { $0.stringValue == text }, text)
    }
}
