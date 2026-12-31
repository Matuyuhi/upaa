import AppKit

extension NSView {
    /// Pins the view to the edges of other (usually its superview), inset by the given amount, or at the top and the bottom by
    /// vertical.
    func pin(to other: NSView, inset: CGFloat = 0, vertical: CGFloat? = nil) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -inset),
            topAnchor.constraint(equalTo: other.topAnchor, constant: vertical ?? inset),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -(vertical ?? inset)),
        ])
    }
}
