import AppKit

/// Tabs closed in any window, newest first, for File > Reopen Closed Tab and File > Recent Tabs (#137), and those open when
/// upaa quit, which File > Reopen Tabs from Last Time opens all at once (#422). Each keeps its name, when it closed, and its
/// panes with their screens and the scrollback above them (TerminalSession.history), which show above the new shells of a
/// tab opened again.
///
/// With a retention of days, each tab is a file in the user's Caches folder, which only the user can read since a
/// screen can hold secrets, and is deleted once it is older or past the newest `limit`: at launch, when a tab closes,
/// when the menu opens, and every `pruneInterval`. With none (0 days), nothing is written, the files there are deleted,
/// and the tabs are kept in memory until upaa quits.
final class ClosedTabs: NSObject, NSMenuDelegate {
    struct Tab: Codable {
        /// The tab's own (LastPane.tab).
        let id: UUID
        /// As the tab list named it.
        let title: String
        /// The directory of the pane that gets the keyboard when it opens again (pane).
        let cwd: String
        let closed: Date
        /// Where it opens again in the window's order: where it was in its window, or 0 for a tab of a closed window
        /// (#224).
        let index: Int
        /// The Claude Code session that ran in that pane, resumed when it opens again (#146).
        let claude: String?
        /// Its colors, which it takes again (#302); nil in a file from before them.
        let colors: TabColors?
        /// How many bytes each pane's screen takes, in the panes' order (LastPane.index), and which of them that pane is;
        /// nil in a file from before the others were kept.
        let lengths: [Int]?
        let pane: Int?
        /// The panes and their places in its splits (LastPane.entries); nil in a file from before they were kept, whose tab
        /// opens with that pane alone.
        let panes: [[String: String]]?
    }

    /// The most tabs kept: those open at a quit, which come with it all at once, leave room for those closed before.
    static let limit = 50
    /// The most tabs in the menu.
    private static let menuLimit = 20
    /// How often tabs past the retention are deleted while upaa runs, besides when a tab closes or the menu opens.
    private static let pruneInterval: TimeInterval = 60 * 60
    private static let secondsPerDay: TimeInterval = 24 * 60 * 60
    /// Only the user can read the folder and the files.
    private static let folderMode = 0o700
    private static let fileMode = 0o600
    /// The bundle identifier outside the .app, as in Resources/Info.plist.
    private static let bundleIdentifier = "com.matuyuhi.upaa"
    /// Ends a file's first line, the Tab as JSON; the screen follows.
    private static let headerEnd = UInt8(ascii: "\n")
    /// Room for that line, far more than a title and a directory take.
    private static let headerLimit = 64 * 1024

    /// ~/Library/Caches/com.matuyuhi.upaa/closed-tabs.
    static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? bundleIdentifier)
        .appendingPathComponent("closed-tabs")

    private(set) var tabs: [Tab] = []
    /// The screens kept in memory: with no retention, or when the file could not be written.
    private var screens: [UUID: Data] = [:]
    private var timer: Timer?

    /// A tab was taken out to open again, with its panes' screens (take).
    var onTake: ((Tab, [[UInt8]]) -> Void)?

    /// Where the tabs' files are.
    private let folder: URL
    /// How many days a closed tab's screen is kept on disk; 0 keeps none on disk.
    var days: Int {
        didSet { if days != oldValue { prune() } }
    }

    init(days: Int, folder: URL) {
        self.days = days
        self.folder = folder
        super.init()
        // With no retention, the files of an earlier launch are only deleted (prune).
        let files = days == 0 ? [] : (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            if let tab = Self.header(of: file) { tabs.append(tab) } else { try? FileManager.default.removeItem(at: file) }
        }
        tabs.sort { $0.closed > $1.closed }
        prune()
        timer = Timer.scheduledTimer(withTimeInterval: Self.pruneInterval, repeats: true) { [weak self] _ in self?.prune() }
    }

    /// Keeps a tab that has just closed, with its panes and their screens; pane is the one that gets the keyboard when it
    /// opens again.
    func add(id: UUID, title: String, index: Int, screens: [[UInt8]], panes: [LastPane], pane: LastPane) {
        let tab = Tab(id: id, title: title, cwd: pane.cwd, closed: Date(), index: index, claude: pane.session,
                      colors: pane.colors, lengths: screens.map(\.count), pane: pane.index, panes: panes.map(\.entries))
        let screen = Array(screens.joined())
        tabs.insert(tab, at: 0)
        if days == 0 || !write(tab, screen: screen) { self.screens[tab.id] = Data(screen) }
        prune()
    }

    /// Takes a tab out of the list, with what to show above each pane's new shell: its screen, then a line saying when it
    /// closed. The newest without an id. No screens for a tab whose file is gone.
    func take(_ id: UUID? = nil) -> (tab: Tab, screens: [[UInt8]])? {
        let index = id.map { id in tabs.firstIndex { $0.id == id } } ?? tabs.indices.first
        guard let index else { return nil }
        let tab = tabs.remove(at: index)
        let file = folder.appendingPathComponent(tab.id.uuidString)
        let saved = screens.removeValue(forKey: tab.id)
            ?? (try? Data(contentsOf: file)).flatMap { data in data.firstIndex(of: Self.headerEnd).map { data[($0 + 1)...] } }
        try? FileManager.default.removeItem(at: file)
        guard var rest = saved else {
            onTake?(tab, [])
            return (tab, [])
        }
        let reset = "\u{1b}[0m", dim = "\u{1b}[2m"
        let when = tab.closed.formatted(date: .abbreviated, time: .shortened)
        let line = "\(reset)\r\n\(dim)" + String(localized: "Restored from \(when)") + "\(reset)\r\n"
        let panes = (tab.lengths ?? [rest.count]).map { length -> [UInt8] in
            let screen = rest.prefix(max(0, length))
            rest = rest.dropFirst(screen.count)
            return screen.isEmpty ? [] : Array(screen) + Array(line.utf8)
        }
        onTake?(tab, panes)
        return (tab, panes)
    }

    /// File > Recent Tabs > Clear Recent Tabs.
    @objc func clear(_ sender: Any?) {
        for tab in tabs { try? FileManager.default.removeItem(at: folder.appendingPathComponent(tab.id.uuidString)) }
        tabs = []
        screens = [:]
    }

    /// Deletes the tabs past the retention and past the newest `limit`, and with no retention every file.
    private func prune() {
        let oldest = Date().addingTimeInterval(-Double(days) * Self.secondsPerDay)
        let dropped = tabs.enumerated().filter { $0.offset >= Self.limit || (days > 0 && $0.element.closed < oldest) }
        tabs.removeAll { tab in dropped.contains { $0.element.id == tab.id } }
        // With no retention, the tabs kept on disk go with their files, so that none is listed without its screen.
        if days == 0 { tabs.removeAll { screens[$0.id] == nil } }
        for (_, tab) in dropped { screens[tab.id] = nil }
        let keep = days == 0 ? [] : Set(tabs.map(\.id.uuidString))
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where !keep.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    /// Writes the tab's file, readable only by the user. false if it could not.
    private func write(_ tab: Tab, screen: [UInt8]) -> Bool {
        let manager = FileManager.default
        guard (try? manager.createDirectory(at: folder, withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: Self.folderMode])) != nil,
              (try? manager.setAttributes([.posixPermissions: Self.folderMode], ofItemAtPath: folder.path)) != nil,
              let header = try? JSONEncoder().encode(tab)
        else { return false }
        return manager.createFile(atPath: folder.appendingPathComponent(tab.id.uuidString).path,
                                  contents: header + [Self.headerEnd] + screen, attributes: [.posixPermissions: Self.fileMode])
    }

    /// The tab a file keeps, or nil if it is not one.
    private static func header(of file: URL) -> Tab? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: headerLimit), let end = start.firstIndex(of: headerEnd),
              let tab = try? JSONDecoder().decode(Tab.self, from: start[..<end]), tab.id.uuidString == file.lastPathComponent
        else { return nil }
        return tab
    }

    // MARK: File > Recent Tabs

    /// The items have no keys, so a key press need not fill the menu (menuNeedsUpdate) to look for one.
    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool {
        false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        prune()
        menu.removeAllItems()
        guard !tabs.isEmpty else {
            menu.addItem(withTitle: String(localized: "No Closed Tabs"), action: nil, keyEquivalent: "").isEnabled = false
            return
        }
        for tab in tabs.prefix(Self.menuLimit) {
            let item = NSMenuItem(title: tab.title, action: #selector(TabbedWindow.reopenRecentTab(_:)), keyEquivalent: "")
            item.representedObject = tab.id
            let detail = "  \(Chrome.place(tab.cwd)) · \(tab.closed.formatted(.relative(presentation: .named)))"
            let title = NSMutableAttributedString(string: tab.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
            title.append(NSAttributedString(string: detail, attributes: [
                .font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor,
            ]))
            item.attributedTitle = title
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Clear Recent Tabs"), action: #selector(clear(_:)), keyEquivalent: "").target = self
    }
}
