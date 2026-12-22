import AppKit

/// A stack of rows with a hairline between them, as System Settings draws a group.
final class SettingsRows: NSStackView {
    convenience init(views: [NSView]) {
        self.init(frame: .zero)
        orientation = .vertical
        spacing = 0
        for view in views {
            addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        let line = 1 / (window?.backingScaleFactor ?? 1)
        // Above each row after the first, leaving out rows not shown (an empty list of fallbacks).
        for view in arrangedSubviews.filter({ !$0.isHidden && $0.frame.height > 0 }).dropFirst() {
            let top = isFlipped ? view.frame.minY : view.frame.maxY - line
            NSRect(x: view.frame.minX, y: top, width: view.frame.width, height: line).fill()
        }
    }
}
