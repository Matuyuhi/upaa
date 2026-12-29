import AppKit
import XCTest

extension NSView {
    /// The buttons among the views in it.
    var buttons: [NSButton] { subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? $0.buttons } }

    func button(_ title: String) throws -> NSButton { try XCTUnwrap(buttons.first { $0.title == title }, title) }
}
