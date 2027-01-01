import AppKit

/// A tab where Claude Code waits for the user, with its pane that has waited longest.
struct WaitingTab {
    /// The pane's shell's process ID.
    let pane: Int32
    let title: String
    let wait: ClaudeWait

    /// How wide its row in the list is, up to the time at its end, and the space between the title and the time.
    static let rowWidth: CGFloat = 320
    private static let rowGap: CGFloat = 12
    /// How its title looks in a menu.
    private static let name: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: 0)]

    /// The tabs in the order the user goes through them: the longest wait first.
    static func order(_ tabs: [WaitingTab]) -> [WaitingTab] {
        tabs.sorted { $0.wait.since < $1.wait.since }
    }

    /// The pane to go to from a pane, with the waiting tabs in their order: the one after it, around from the last to the
    /// first, and from any other pane the first. With none waiting, the first of those that finished.
    static func next(after pane: Int32?, waiting: [WaitingTab], finished: [Int32]) -> Int32? {
        guard !waiting.isEmpty else { return finished.first }
        let index = waiting.firstIndex { $0.pane == pane }
        return waiting[index.map { ($0 + 1) % waiting.count } ?? 0].pane
    }

    /// Its row in the list of the tabs that wait (AppDelegate.listWaitingTabs): the title and how long it has waited, over
    /// what for and Claude Code's line about it, each cut to fit.
    func row(now: Date) -> NSAttributedString {
        let lines = NSMutableParagraphStyle()
        lines.tabStops = [NSTextTab(textAlignment: .right, location: Self.rowWidth)]
        let detail: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: Chrome.smallText),
                                                     .foregroundColor: NSColor.secondaryLabelColor]
        let waited = Duration.seconds(max(0, now.timeIntervalSince(wait.since))).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 1,
                   fractionalPart: .hide(rounded: .down)))
        let time = NSAttributedString(string: waited, attributes: detail)
        let row = NSMutableAttributedString()
        row.append(Self.cut(title, Self.name, to: Self.rowWidth - Self.rowGap - time.size().width))
        row.append(NSAttributedString(string: "\t", attributes: Self.name))
        row.append(time)
        row.append(NSAttributedString(string: "\n", attributes: detail))
        row.append(Self.cut([wait.need.words, wait.message].filter { !$0.isEmpty }.joined(separator: "  "), detail,
                            to: Self.rowWidth))
        row.addAttribute(.paragraphStyle, value: lines, range: NSRange(location: 0, length: row.length))
        return row
    }

    /// In one line, for the Dock's menu: the title, cut to fit, and what it waits for.
    var line: String {
        let need = " · " + wait.need.words
        let room = Self.rowWidth - NSAttributedString(string: need, attributes: Self.name).size().width
        return Self.cut(title, Self.name, to: room).string + need
    }

    /// The text no wider than width, with … at its end where it was cut. A menu takes its items' whole width. No
    /// character is narrower than a point, so a long text is not measured one character after another.
    private static func cut(_ text: String, _ attributes: [NSAttributedString.Key: Any], to width: CGFloat) -> NSAttributedString {
        var kept = String(text.prefix(Int(width)))
        var line = NSAttributedString(string: text, attributes: attributes)
        while line.size().width > width, !kept.isEmpty {
            kept.removeLast()
            line = NSAttributedString(string: kept + "…", attributes: attributes)
        }
        return line
    }
}
