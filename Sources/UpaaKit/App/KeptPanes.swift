import Foundation

/// The panes kept for the next launch, in the defaults. Those are the same for the upaas that run at the same time, such as
/// an installed one and one built in a checkout, so each entry says which upaa keeps it: one changes only its own, and a
/// launch takes over those of the upaas that have ended (#589).
struct KeptPanes {
    /// Named after what was kept at first.
    private static let key = "claude-sessions"
    /// Which upaa keeps an entry, beside what the pane has there (LastPane.entries); none in one from before this.
    private static let upaaKey = "upaa"
    /// Goes before the name of an upaa that quits, whose process is still there for a moment.
    private static let quitMark = "quit "

    private let defaults: UserDefaults
    /// This upaa's, which no other has (Processes.name).
    private let name: String
    /// Whether the upaa with a name still runs.
    private let runs: (String) -> Bool

    init(in defaults: UserDefaults, as name: String, runs: @escaping (String) -> Bool) {
        self.defaults = defaults
        self.name = name
        self.runs = runs
    }

    /// Read each time, since the other upaas change theirs.
    private var entries: [[String: String]] { defaults.array(forKey: Self.key) as? [[String: String]] ?? [] }

    /// At launch: the panes of the upaas that have ended, which this one keeps from now on. Those of the upaa that changed
    /// its own last come first.
    func takeOver() -> [LastPane] {
        let entries = entries
        let running = Set(entries.compactMap { $0[Self.upaaKey] }).filter(runs)
        func isRunning(_ entry: [String: String]) -> Bool { entry[Self.upaaKey].map(running.contains) ?? false }
        var ended: [(upaa: String?, panes: [LastPane])] = []
        for entry in entries where !isRunning(entry) {
            guard let pane = LastPane(entries: entry) else { continue }
            if let index = ended.firstIndex(where: { $0.upaa == entry[Self.upaaKey] }) {
                ended[index].panes.append(pane)
            } else {
                ended.append((entry[Self.upaaKey], [pane]))
            }
        }
        guard !ended.isEmpty else { return [] }
        let panes = Self.together(ended.reversed().map(\.panes))
        defaults.set(entries.filter(isRunning) + Self.entries(of: panes, keptBy: name), forKey: Self.key)
        return panes
    }

    /// Keeps the panes as this upaa's, in place of those it kept before; nothing is written while they are the same. With
    /// quitting, the next launch takes them over even while this process is still there.
    func keep(_ panes: [LastPane], quitting: Bool = false) {
        let entries = entries
        let own = Self.entries(of: panes, keptBy: quitting ? Self.quitMark + name : name)
        guard entries.filter({ $0[Self.upaaKey] == name }) != own else { return }
        defaults.set(entries.filter { $0[Self.upaaKey] != name } + own, forKey: Self.key)
    }

    /// The tabs that the other upaas keep: once takeOver was called, those that still run.
    var tabsOfOthers: Set<UUID> {
        let others = entries.filter { $0[Self.upaaKey] != name }.compactMap(LastPane.init(entries:))
        return Set(others.compactMap { $0.tab.flatMap(UUID.init(uuidString:)) })
    }

    private static func entries(of panes: [LastPane], keptBy upaa: String) -> [[String: String]] {
        panes.map { $0.entries.merging([upaaKey: upaa]) { $1 } }
    }

    /// The panes of several upaas as those of one. Each has numbered its windows from 0, so a window with the number of one
    /// before it gets a free number. A tab that two of them kept, as an older upaa running beside this one keeps the tabs
    /// of both, is there once.
    private static func together(_ upaas: [[LastPane]]) -> [LastPane] {
        var tabs: Set<String> = []
        var windows: Set<Int> = []
        return upaas.flatMap { all -> [LastPane] in
            let panes = all.filter { pane in !(pane.tab.map(tabs.contains) ?? false) }
            tabs.formUnion(panes.compactMap(\.tab))
            let own = Set(panes.map(\.window))
            let taken = own.intersection(windows).sorted()
            windows.formUnion(own)
            var numbers: [Int: Int] = [:]
            for window in taken {
                let free = (0...windows.count).first { !windows.contains($0) }!
                numbers[window] = free
                windows.insert(free)
            }
            return panes.map { pane in
                var pane = pane
                pane.window = numbers[pane.window] ?? pane.window
                return pane
            }
        }
    }
}
