import AppKit

/// Tabs closed in any window, newest first, for File > Reopen Closed Tab and File > Recent Tabs (#137), and those open when
/// upaa quit, which File > Reopen Tabs from Last Time opens all at once (#422). Each keeps its name, when it closed, and its
/// panes with their screens and the scrollback above them (TerminalSession.history), which show above the new shells of a
/// tab opened again. The open tabs have their files among them too, for the launch after a crash (OpenScreens).
///
/// With a retention of days, each tab is a file in the user's Caches folder, which only the user can read since a
/// screen can hold secrets, and is deleted once it is older or past the newest `limit`: at launch, when a tab closes,
/// when the menu opens, and every `pruneInterval`. With none (0 days), nothing is written, the files there are deleted,
/// and the tabs are kept in memory until upaa quits.
final class ClosedTabs: NSObject, NSMenuDelegate {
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
    /// The tabs open now, whose files are not in the list.
    private var open: Set<UUID> = []
    /// Where the open tabs' screens are read and written: milliseconds for a long one, which would hold up the main thread.
    static let writing = DispatchQueue(label: "com.matuyuhi.upaa.open-tabs", qos: .utility)
    private var timer: Timer?

    /// A tab was taken out to open again, with its panes' screens (take).
    var onTake: ((Tab, [[UInt8]]) -> Void)?

    /// Where the tabs' files are.
    private let folder: URL
    /// How many days a closed tab's screen is kept on disk; 0 keeps none on disk.
    var days: Int {
        didSet { if days != oldValue { prune() } }
    }

    /// The tabs open in another upaa (openElsewhere, KeptPanes.tabsOfOthers) are not listed: their files are that one's.
    init(days: Int, folder: URL, openElsewhere: Set<UUID>) {
        self.days = days
        self.folder = folder
        super.init()
        // With no retention, the files of an earlier launch are only deleted (prune).
        let files = days == 0 ? [] : (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            guard let tab = Self.header(of: file) else {
                try? FileManager.default.removeItem(at: file)
                continue
            }
            if !openElsewhere.contains(tab.id) { tabs.append(tab) }
        }
        tabs.sort { $0.closed > $1.closed }
        prune()
        timer = Timer.scheduledTimer(withTimeInterval: Self.pruneInterval, repeats: true) { [weak self] _ in self?.prune() }
    }

    /// Keeps a tab that has just closed, with its panes and their screens; pane is the one that gets the keyboard when it
    /// opens again.
    func add(id: UUID, title: String, index: Int, screens: [[UInt8]], panes: [LastPane], pane: LastPane) {
        let tab = Tab(id: id, title: title, index: index, closed: Date(), screens: screens, panes: panes, pane: pane)
        tabs.insert(tab, at: 0)
        open.remove(id)
        if days == 0 || !put(Self.write(tab, screens: screens, in: folder), for: id) {
            self.screens[id] = Data(screens.joined())
        }
        prune()
    }

    /// Which tabs are open now. The file of one that is not any more is deleted, unless it was kept as it closed (add).
    func follow(open ids: Set<UUID>) {
        for id in open.subtracting(ids) { try? FileManager.default.removeItem(at: file(of: id)) }
        open = ids
    }

    /// Writes the file of an open tab (follow) with its screens as they are, dated now, in place of its last one, and calls
    /// written once it is there. Nothing is written with no retention.
    func write(_ tab: OpenTab, now: Date, written: @escaping () -> Void) {
        guard days > 0 else { return }
        let folder = folder
        Self.writing.async {
            let screens = tab.screens()
            let new = Self.write(Tab(id: tab.id, title: tab.title, index: 0, closed: now, screens: screens, panes: tab.panes,
                                     pane: tab.pane), screens: screens, in: folder)
            DispatchQueue.main.async { [self] in
                // It may have closed meanwhile, with a newer file, or the retention may be none by now.
                if days > 0, open.contains(tab.id) {
                    if put(new, for: tab.id) { written() }
                } else if let new {
                    try? FileManager.default.removeItem(at: new)
                }
            }
        }
    }

    /// Whether the tab has its file.
    func hasFile(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: file(of: id).path) }

    private func file(of id: UUID) -> URL { folder.appendingPathComponent(id.uuidString) }

    /// A tab of the list, with what to show above each pane's new shell: its screen, then a line saying when it closed. The
    /// newest without an id. No screens for a tab whose file is gone. It stays in the list until it is open (take).
    func read(_ id: UUID? = nil) -> (tab: Tab, screens: [[UInt8]])? {
        let index = id.map { id in tabs.firstIndex { $0.id == id } } ?? tabs.indices.first
        guard let index else { return nil }
        let tab = tabs[index]
        let saved = screens[tab.id] ?? (try? Data(contentsOf: file(of: tab.id))).flatMap { data in
            data.firstIndex(of: Self.headerEnd).map { data[($0 + 1)...] }
        }
        guard var rest = saved else { return (tab, []) }
        let reset = "\u{1b}[0m", dim = "\u{1b}[2m"
        let when = tab.closed.formatted(date: .abbreviated, time: .shortened)
        let line = "\(reset)\r\n\(dim)" + String(localized: "Restored from \(when)") + "\(reset)\r\n"
        let panes = (tab.lengths ?? [rest.count]).map { length -> [UInt8] in
            let screen = rest.prefix(max(0, length))
            rest = rest.dropFirst(screen.count)
            return screen.isEmpty ? [] : Array(screen) + Array(line.utf8)
        }
        return (tab, panes)
    }

    /// Takes a tab, or the newest without an id, out of the list, as it is open again.
    @discardableResult
    func take(_ id: UUID? = nil) -> (tab: Tab, screens: [[UInt8]])? {
        guard let taken = read(id) else { return nil }
        tabs.removeAll { $0.id == taken.tab.id }
        screens[taken.tab.id] = nil
        try? FileManager.default.removeItem(at: file(of: taken.tab.id))
        onTake?(taken.tab, taken.screens)
        return taken
    }

    /// File > Recent Tabs > Clear Recent Tabs.
    @objc func clear(_ sender: Any?) {
        for tab in tabs { try? FileManager.default.removeItem(at: file(of: tab.id)) }
        tabs = []
        screens = [:]
    }

    /// Deletes the tabs past the retention and past the newest `limit`, and with no retention every file. The files that are
    /// not of this list stay otherwise: an open tab's, one still being written, and those of another upaa running at the
    /// same time (#589). What is left of them, the next launch sorts out.
    private func prune() {
        let oldest = Date().addingTimeInterval(-Double(days) * Self.secondsPerDay)
        let dropped = tabs.enumerated().filter { $0.offset >= Self.limit || (days > 0 && $0.element.closed < oldest) }
            .map(\.element.id)
        tabs.removeAll { dropped.contains($0.id) }
        // With no retention, the tabs kept on disk go with their files, so that none is listed without its screen.
        if days == 0 { tabs.removeAll { screens[$0.id] == nil } }
        for id in dropped { screens[id] = nil }
        let files = days > 0 ? dropped.map(file(of:))
            : (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    /// Writes a file for the tab, readable only by the user, under a name of its own (put). nil if it could not.
    private static func write(_ tab: Tab, screens: [[UInt8]], in folder: URL) -> URL? {
        let manager = FileManager.default
        guard (try? manager.createDirectory(at: folder, withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: folderMode])) != nil,
              (try? manager.setAttributes([.posixPermissions: folderMode], ofItemAtPath: folder.path)) != nil,
              var data = try? JSONEncoder().encode(tab)
        else { return nil }
        data.append(headerEnd)
        for screen in screens { data.append(contentsOf: screen) }
        let file = folder.appendingPathComponent(UUID().uuidString)
        return manager.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: fileMode]) ? file : nil
    }

    /// Puts a new file in the place of the tab's last one, in one step, so that one of them is there whole however upaa ends.
    /// false if it could not.
    private func put(_ new: URL?, for id: UUID) -> Bool {
        guard let new else { return false }
        if rename(new.path, file(of: id).path) == 0 { return true }
        try? FileManager.default.removeItem(at: new)
        return false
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
