import AppKit

/// A context menu whose items run closures.
final class ClosureMenu: NSMenu {
    private var actions: [() -> Void] = []

    init(_ items: [(title: String, action: () -> Void)]) {
        super.init(title: "")
        for (index, item) in items.enumerated() {
            let menuItem = addItem(withTitle: item.title, action: #selector(run(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.tag = index
            actions.append(item.action)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func run(_ sender: NSMenuItem) {
        actions[sender.tag]()
    }
}
