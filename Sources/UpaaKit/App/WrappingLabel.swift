import AppKit

/// A label that wraps at the width the layout gives it. A wrapping NSTextField sizes its height for
/// preferredMaxLayoutWidth, so that follows its width, which changes with the panel's. The value is the width of the
/// alignment rectangle, which is narrower than the frame, so the frame's width would leave a line that only just
/// wraps measured as one line and its end cut off.
final class WrappingLabel: NSTextField {
    override func layout() {
        super.layout()
        let width = alignmentRect(forFrame: frame).width
        if preferredMaxLayoutWidth != width { preferredMaxLayoutWidth = width }
    }
}
