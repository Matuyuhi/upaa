import AppKit

/// The rows of a view of the right panel. Another list of them makes only the views that are new and leaves the others, as
/// Claude Code can change a file or print a link every second, and making all of them again held the window each time
/// (#779).
@MainActor
final class PanelRows<Key: Hashable> {
    let stack = NSStackView()
    private var shown: [(key: Key, view: NSView)] = []

    func show(_ rows: [PanelRow<Key>]) {
        let keys = Set(rows.map(\.key))
        shown.filter { !keys.contains($0.key) }.forEach { $0.view.removeFromSuperview() }
        shown.removeAll { !keys.contains($0.key) }
        let kept = Set(shown.map(\.key))
        for (index, row) in rows.enumerated() {
            if index == shown.count || shown[index].key != row.key {
                var view: NSView?
                // One from further down moves up.
                if kept.contains(row.key), let old = shown[index...].firstIndex(where: { $0.key == row.key }) {
                    view = shown.remove(at: old).view
                    view?.removeFromSuperview()
                }
                let placed = view ?? row.make()
                stack.addFullWidth(placed, at: index, inset: row.inset)
                shown.insert((row.key, placed), at: index)
            }
            if index > 0 { stack.setCustomSpacing(row.top, after: shown[index - 1].view) }
        }
    }
}
