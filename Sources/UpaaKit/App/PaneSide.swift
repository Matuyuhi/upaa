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

    /// The panes of a menu as VoiceOver says them, which does not see the map (PaneMap): two on the same side by their
    /// corners, and otherwise those on the same side by their numbers, in the order of the menu.
    static func spoken(_ panes: [(title: String, frame: NSRect)], from pane: NSRect) -> [String] {
        let sides = panes.map { PaneSide(of: $0.frame, from: pane) }
        return panes.indices.map { index in
            let side = sides[index], title = panes[index].title
            let number = sides[...index].filter { $0 == side }.count
            guard sides.filter({ $0 == side }).count > 1 else { return side.naming(title) }
            if panes.count == 2, let name = side.naming(title, inCornerOf: panes[index].frame, beside: panes[1 - index].frame) {
                return name
            }
            return side.naming(String(localized: "number \(number), \(title)"))
        }
    }

    /// nil when the two on this side are not one above the other beside the pane, or beside each other above or below it.
    private func naming(_ title: String, inCornerOf frame: NSRect, beside other: NSRect) -> String? {
        let isHigher = frame.minY >= other.maxY, isLower = frame.maxY <= other.minY
        let isLeft = frame.maxX <= other.minX, isRight = frame.minX >= other.maxX
        switch self {
        case .left where isHigher, .above where isLeft: return String(localized: "Top left: \(title)")
        case .right where isHigher, .above where isRight: return String(localized: "Top right: \(title)")
        case .left where isLower, .below where isLeft: return String(localized: "Bottom left: \(title)")
        case .right where isLower, .below where isRight: return String(localized: "Bottom right: \(title)")
        default: return nil
        }
    }
}
