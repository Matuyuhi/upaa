import AppKit

extension NSStackView {
    /// Adds the view as wide as the stack inside its insets, less inset on each side: at the end, or before the arranged
    /// view at index.
    func addFullWidth(_ view: NSView, at index: Int? = nil, inset: CGFloat = 0) {
        if let index, index < arrangedSubviews.count {
            // Among the subviews too, whose order VoiceOver reads in; the stack would put it last there.
            addSubview(view, positioned: .below, relativeTo: arrangedSubviews[index])
            insertArrangedSubview(view, at: index)
        } else {
            addArrangedSubview(view)
        }
        view.widthAnchor.constraint(equalTo: widthAnchor, constant: -edgeInsets.left - edgeInsets.right - 2 * inset)
            .isActive = true
    }
}
