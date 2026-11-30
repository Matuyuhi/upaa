import AppKit

/// Fills File > New Claude Tab In as it opens (#146): the folders Claude Code was last started in, and a folder to choose.
/// Its items go to the key window's TabbedWindow.
final class ClaudeFolders: NSObject, NSMenuDelegate {
    /// How many folders the menu lists.
    private static let limit = 10

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let folders = ClaudeCode.recentFolders(limit: Self.limit)
        if folders.isEmpty {
            menu.addItem(withTitle: String(localized: "No Recent Folders"), action: nil, keyEquivalent: "").isEnabled = false
        }
        let home = NSHomeDirectory()
        for folder in folders {
            let title = folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder
            menu.addItem(withTitle: title, action: #selector(TabbedWindow.newClaudeTab(_:)), keyEquivalent: "")
                .representedObject = folder
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Choose Folder…"), action: #selector(TabbedWindow.chooseClaudeFolder(_:)),
                     keyEquivalent: "")
    }
}
