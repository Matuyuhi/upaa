import AppKit

/// The right panel's Links view (design A3, 5, and #254): the web addresses the selected tab's panes printed, under a
/// heading for each host, the host with the newest link first and the newest first under each. A click opens one
/// (LinkOpener: a question the first time for a domain, a warning for one marked with a sign); its menu also copies it.
/// A pull request's row says how it stands (#490), and a click opens the failed check's page while its CI fails.
final class LinksPanel: NSView {
    /// The config the links are checked against, as it is now.
    var config: () -> Config = { Config() }
    private var shown: (links: [Link], config: Config)?
    /// The links last given, listed once the panel shows.
    private var latest: [Link] = []
    /// The pull requests among the links listed, as they stood then. Each one's row is in a place of its own, for a new row
    /// to take over once it stands otherwise.
    private struct Listed {
        let pullRequest: PullRequest, link: Link, check: LinkCheck, place: NSView
        var state: PullRequestState?
    }
    private var pullRequests: [Listed] = []
    /// Their repositories (PullRequest.fullName): with more than one, each row says its own.
    private var repositories: Set<String> = []
    private let rows = NSStackView()
    /// Sizes from the design (A3, 5): the space above a note, a group's heading and each link, and a link's row.
    private static let gap = (note: CGFloat(6), group: CGFloat(10), link: CGFloat(2))
    private static let linkPadding = NSEdgeInsets(top: 7, left: 8, bottom: 7, right: 8)
    private static let lineSpacing: CGFloat = 1
    /// Between a pull request's mark and its lines.
    private static let markGap: CGFloat = 8

    override init(frame: NSRect) {
        super.init(frame: frame)
        let scroll = Chrome.scroller(rows)
        addSubview(scroll)
        scroll.pin(to: self)
        show([])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Lists links, which are newest first. They are listed again when the config changes, as what is trusted may have.
    /// Not while the panel is hidden, which it is unless the links are picked: a row for each of thousands of links
    /// took most of a second each time new ones came (#300).
    func show(_ links: [Link]) {
        latest = links
        guard !isHiddenOrHasHiddenAncestor else { return }
        let config = self.config()
        guard shown.map({ $0.links != links || $0.config !== config }) ?? true else { return showStates() }
        shown = (links, config)
        pullRequests = []
        repositories = Set(links.compactMap { PullRequest($0.address)?.fullName })
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        add(Chrome.panelHeading(Chrome.label(String(localized: "Links in This Session · \(links.count)"), size: Chrome.smallText,
                                             weight: .semibold, color: .secondaryLabelColor)), inset: Chrome.noteInset)
        if links.isEmpty {
            add(Chrome.label(String(localized: "No links yet"), size: Chrome.text, color: .secondaryLabelColor),
                inset: Chrome.noteInset, top: Self.gap.note)
        }
        // Each host once, where its newest link puts it.
        var hosts: [String] = []
        var groups: [String: [(link: Link, check: LinkCheck)]] = [:]
        for link in links {
            let check = config.check(link.address)
            if groups[check.host] == nil { hosts.append(check.host) }
            groups[check.host, default: []].append((link, check))
        }
        for host in hosts {
            let members = groups[host] ?? []
            let heading = NSStackView(views: [
                Chrome.label(host.isEmpty ? String(localized: "Other") : host, size: Chrome.smallText, color: .secondaryLabelColor),
                Chrome.spacer(),
                Chrome.label("\(members.count)", size: Chrome.smallText, color: .secondaryLabelColor),
            ])
            add(heading, inset: Chrome.noteInset, top: Self.gap.group)
            for (link, check) in members {
                guard let pullRequest = PullRequest(link.address) else {
                    add(row(link, check), top: Self.gap.link)
                    continue
                }
                let listed = Listed(pullRequest: pullRequest, link: link, check: check, place: NSView(),
                                    state: PullRequestReads.shared.state(of: pullRequest, now: Date()))
                fill(listed)
                add(listed.place, top: Self.gap.link)
                pullRequests.append(listed)
            }
        }
    }

    /// Makes the rows of the pull requests that stand otherwise than listed again, and only those, as the list can be long.
    private func showStates() {
        for index in pullRequests.indices {
            let state = PullRequestReads.shared.state(of: pullRequests[index].pullRequest, now: Date())
            guard state != pullRequests[index].state else { continue }
            pullRequests[index].state = state
            // The words that changed fade into the new ones.
            let place = pullRequests[index].place
            place.wantsLayer = true
            let fade = CATransition()
            fade.duration = Chrome.animation
            place.layer?.add(fade, forKey: "state")
            fill(pullRequests[index])
        }
    }

    private func fill(_ listed: Listed) {
        listed.place.subviews.forEach { $0.removeFromSuperview() }
        let filled = row(listed.link, listed.check, listed.state.map { (listed.pullRequest, $0) })
        listed.place.addSubview(filled)
        filled.pin(to: listed.place)
    }

    /// Reads how the pull requests listed stand, when that is due. Called every few seconds while the panel shows.
    func readPullRequests() {
        PullRequestReads.read(pullRequests.map(\.pullRequest)) { [weak self] in self?.showStates() }
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        show(latest)
    }

    /// A link's row; for a pull request known to stand somehow, one that says so.
    private func row(_ link: Link, _ check: LinkCheck, _ standing: (pullRequest: PullRequest, state: PullRequestState)? = nil) -> NSView {
        let url = URL(string: link.address)
        let about = url.map(Self.describe) ?? (title: link.address, place: nil)
        // Where it is: a GitHub repository, else the host as written (in its Unicode form for an international one).
        let host = url?.host ?? check.host
        var meta = "\(about.place ?? (check.unicode.isEmpty ? host : check.unicode)) · \(link.seen.formatted(date: .omitted, time: .shortened))"
        if check.verdict == .warn, !check.trusted.isEmpty { meta += " · " + String(localized: "looks like \(check.trusted)") }
        let title = Chrome.label(about.title, size: Chrome.largeText)
        var second = Chrome.label(meta, size: Chrome.smallText, mono: true, color: check.verdict == .warn ? Chrome.warning : .secondaryLabelColor)
        var mark: [NSView] = []
        // The failed check's page, which a click opens in place of the link.
        var page: String?
        if let (pullRequest, state) = standing {
            if !state.title.isEmpty { title.stringValue = state.title }
            title.lineBreakMode = .byTruncatingTail
            second = Self.standing(of: pullRequest.name(among: repositories), state)
            mark = [PullRequestMark(state)]
            if case .failed(_, let failed)? = state.checks { page = failed }
        }
        let lines = NSStackView(views: [title, second])
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = Self.lineSpacing
        var views = mark + [lines]
        if check.verdict == .warn || check.verdict == .refuse {
            let sign = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: check.problem)!)
            sign.contentTintColor = Chrome.warning
            views += [Chrome.spacer(), sign]
        }
        let row = Clickable(cornerRadius: Chrome.rowRadius, selected: false, views, spacing: mark.isEmpty ? 0 : Self.markGap,
                            padding: Self.linkPadding)
        // With a mark or a sign beside the lines, the row would take its height from that.
        row.heightAnchor.constraint(equalTo: lines.heightAnchor, constant: Self.linkPadding.top + Self.linkPadding.bottom).isActive = true
        row.toolTip = [link.address, check.verdict == .warn ? check.problem : page].compactMap { $0 }.joined(separator: "\n")
        let open = { [weak self] (address: String) in LinkOpener.open(address, config: self?.config() ?? Config(), window: self?.window) }
        row.onClick = { open(page ?? link.address) }
        var items: [(title: String, action: () -> Void)] = [
            (String(localized: "Open Link"), { open(link.address) }),
            (String(localized: "Copy Link"), {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link.address, forType: .string)
            }),
        ]
        if check.verdict == .open, !check.trusted.isEmpty {
            items.append((String(localized: "Stop Trusting This Domain"), { [weak self] in
                LinkOpener.distrust([check.trusted], window: self?.window)
            }))
        }
        row.menu = Menu(items)
        return row
    }

    private func add(_ view: NSView, inset: CGFloat = 0, top: CGFloat = 0) {
        rows.addFullWidth(view, inset: inset)
        if let previous = rows.arrangedSubviews.dropLast().last { rows.setCustomSpacing(top, after: previous) }
    }

    /// A short name for an address, and, on GitHub, its repository.
    static func describe(_ url: URL) -> (title: String, place: String?) {
        let host = url.host?.lowercased() ?? ""
        let parts = url.path.split(separator: "/").map(String.init)
        if host == "github.com" || host == "www.github.com" {
            let repository = parts.prefix(2).joined(separator: "/")
            var title = parts.dropFirst(2).joined(separator: "/")
            // As text, since a number put into a text gets the language's thousands separator.
            if parts.count >= 4, let number = Int(parts[3]).map(String.init) {
                switch parts[2] {
                case "pull": title = String(localized: "PR #\(number)")
                case "issues": title = String(localized: "Issue #\(number)")
                case "discussions": title = String(localized: "Discussion #\(number)")
                default: break
                }
            }
            return (title.isEmpty ? repository.isEmpty ? host : repository : title, repository.isEmpty ? nil : repository)
        }
        if host == "notion.so" || host.hasSuffix(".notion.so") || host.hasSuffix(".notion.site") {
            // A page's address ends with its name, words joined by hyphens, and a 32-digit id.
            let name = (parts.last ?? "").replacingOccurrences(of: "-?[0-9a-f]{32}$", with: "", options: .regularExpression)
                .replacingOccurrences(of: "-", with: " ")
            return (name.isEmpty ? String(localized: "Notion page") : name, nil)
        }
        return (parts.isEmpty ? host : "/" + parts.joined(separator: "/"), nil)
    }
}

/// A context menu whose items run closures.
private final class Menu: NSMenu {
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
