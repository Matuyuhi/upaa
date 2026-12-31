import AppKit

/// Lays views out left to right in rows, wrapping at its own width, and has those in sight.
final class FlowView: SightView {
    private static let spacing: CGFloat = 4

    /// make makes the view at an index of sizes.
    init(sizes: [NSSize], isVoiceOverOn: @escaping () -> Bool, make: @escaping (Int) -> NSView) {
        super.init(isVoiceOverOn: isVoiceOverOn)
        show(Array(sizes.indices), arrange: { Self.places(sizes, width: $0) }, make: make)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private static func places(_ sizes: [NSSize], width: CGFloat) -> [NSRect] {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        return sizes.map { size in
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            defer {
                x += size.width + spacing
                rowHeight = max(rowHeight, size.height)
            }
            return NSRect(x: x, y: y, width: min(size.width, width), height: size.height)
        }
    }
}
