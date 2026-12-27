import AppKit

/// On which side of a pane another one in the tab is, to tell the Claude Codes there apart (#702).
enum PaneSide {
    case left, right, above, below

    /// The frames in the window, where up is larger. Panes do not overlap: beside each other comes before one above the other,
    /// for those that are both.
    init(of other: NSRect, from pane: NSRect) {
        if other.maxX <= pane.minX {
            self = .left
        } else if other.minX >= pane.maxX {
            self = .right
        } else {
            self = other.midY > pane.midY ? .above : .below
        }
    }

    /// The pane named by its side and its program's title.
    func naming(_ title: String) -> String {
        switch self {
        case .left: String(localized: "Left: \(title)")
        case .right: String(localized: "Right: \(title)")
        case .above: String(localized: "Above: \(title)")
        case .below: String(localized: "Below: \(title)")
        }
    }
}
