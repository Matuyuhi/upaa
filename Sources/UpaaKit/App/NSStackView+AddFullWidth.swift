import AppKit

extension NSStackView {
    /// Adds the view as wide as the stack inside its insets, less inset on each side.
    func addFullWidth(_ view: NSView, inset: CGFloat = 0) {
        addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: widthAnchor, constant: -edgeInsets.left - edgeInsets.right - 2 * inset).isActive = true
    }
}
