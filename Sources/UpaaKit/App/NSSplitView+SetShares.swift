import AppKit

extension NSSplitView {
    /// Sizes the parts by their shares of the length, which need not add up to 1. A single one gets all of it.
    func setShares(_ shares: [Double]) {
        (window?.contentView ?? self).layoutSubtreeIfNeeded()
        guard shares.count > 1 else { return adjustSubviews() }
        let total = CGFloat(shares.reduce(0, +))
        guard total > 0 else { return }
        let length = (isVertical ? bounds.width : bounds.height) - CGFloat(shares.count - 1) * dividerThickness
        var before: CGFloat = 0
        let ends = shares.dropLast().enumerated().map { index, share -> CGFloat in
            before += CGFloat(share)
            return length * before / total + CGFloat(index) * dividerThickness
        }
        // A divider stops at the next one, so each moves as far as it can, and then from the last one back all the way.
        for index in Array(ends.indices) + ends.indices.reversed() { setPosition(ends[index], ofDividerAt: index) }
    }
}
