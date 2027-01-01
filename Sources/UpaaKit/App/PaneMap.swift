import AppKit

/// A tab's panes, small, with one of them filled, to tell panes of the same name apart in a menu (PaneSide.naming).
enum PaneMap {
    private static let size = NSSize(width: 21, height: 15)
    private static let radius: CGFloat = 2.6
    private static let lineWidth: CGFloat = 0.9
    /// Fainter than the filled pane, in the color that the menu gives both.
    private static let lineAlpha: CGFloat = 0.6
    /// Between the filled pane and the middle of the lines around it.
    private static let inset: CGFloat = 1.2

    /// The frames are in the window, where up is larger, and marked is one of them.
    static func image(of frames: [NSRect], marking marked: NSRect) -> NSImage {
        let tab = frames.reduce(marked) { $0.union($1) }
        let image = NSImage(size: size, flipped: false) { bounds in
            let box = bounds.insetBy(dx: Self.lineWidth / 2, dy: Self.lineWidth / 2)
            let scale = NSSize(width: box.width / max(tab.width, 1), height: box.height / max(tab.height, 1))
            func small(_ frame: NSRect) -> NSRect {
                NSRect(x: box.minX + (frame.minX - tab.minX) * scale.width, y: box.minY + (frame.minY - tab.minY) * scale.height,
                       width: frame.width * scale.width, height: frame.height * scale.height)
            }
            let edge = NSBezierPath(roundedRect: box, xRadius: Self.radius, yRadius: Self.radius)
            NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius).addClip()
            // One path, so that the line between two panes, which both have, is not darker than the others.
            for frame in frames { edge.appendRect(small(frame)) }
            edge.lineWidth = Self.lineWidth
            NSColor.black.withAlphaComponent(Self.lineAlpha).setStroke()
            edge.stroke()
            NSColor.black.setFill()
            small(marked).insetBy(dx: Self.inset, dy: Self.inset).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
