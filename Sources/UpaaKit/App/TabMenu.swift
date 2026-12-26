import AppKit

/// A tab's menu, in the tab list and along the top: the tab's colors (#302), a row of swatches for the name and one for the
/// background, and whether the upaa command may read, type into and close the tab's panes, which starts at Ask Each Time and
/// is not kept.
final class TabMenu: NSObject, NSMenuItemValidation {
    /// The colors of a tab changed.
    private let onColors: () -> Void

    init(onColors: @escaping () -> Void) {
        self.onColors = onColors
    }

    func fill(_ menu: NSMenu, for tab: TabbedWindow.Tab) {
        let colors = NSMenu()
        let parts: [(String, WritableKeyPath<TabColors, TabColor?>)] = [
            (String(localized: "Text"), \.text), (String(localized: "Background"), \.background),
        ]
        for (title, part) in parts {
            let item = NSMenuItem()
            item.view = SwatchRow(title, chosen: tab.colors[keyPath: part]) { [weak self] color in
                tab.colors[keyPath: part] = color
                self?.onColors()
            }
            colors.addItem(item)
        }
        colors.addItem(.separator())
        let clear = colors.addItem(withTitle: String(localized: "Clear Color"), action: #selector(clearColors(_:)),
                                   keyEquivalent: "")
        clear.target = self
        clear.representedObject = tab
        menu.addItem(withTitle: String(localized: "Tab Color"), action: nil, keyEquivalent: "").submenu = colors
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Remote Control"), action: nil, keyEquivalent: "")
        let choices: [(RemoteAccess, String)] = [
            (.allow, String(localized: "Allow")), (.ask, String(localized: "Ask Each Time")),
            (.deny, String(localized: "Deny")),
        ]
        for (access, title) in choices {
            let item = menu.addItem(withTitle: title, action: #selector(setAccess(_:)), keyEquivalent: "")
            item.target = self
            item.tag = access.rawValue
            item.representedObject = tab
            item.state = tab.access == access ? .on : .off
            item.indentationLevel = 1
        }
    }

    /// Clear Color is off for a tab without one.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(clearColors(_:)) || tab(of: item)?.colors != TabColors()
    }

    private func tab(of item: NSMenuItem) -> TabbedWindow.Tab? { item.representedObject as? TabbedWindow.Tab }

    @objc private func setAccess(_ item: NSMenuItem) {
        tab(of: item)?.access = RemoteAccess(rawValue: item.tag) ?? .ask
    }

    @objc private func clearColors(_ item: NSMenuItem) {
        tab(of: item)?.colors = TabColors()
        onColors()
    }
}
