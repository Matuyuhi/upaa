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
    private enum Row: Hashable { case title(Int), empty, links }
    /// The title, and under it the links' view or the words that there are none.
    private let rows = PanelRows<Row>()
    private let linkRows = SightView(isVoiceOverOn: SightView.isVoiceOver)
    /// A row of the links' view: a host's or a link's.
    private struct Listed {
        /// All that its view is made from, but how a pull request stands.
        enum Key: Hashable {
            case host(String, count: Int)
            /// name is a pull request's, which goes by the others' repositories.
            case link(Link, name: String?, config: ObjectIdentifier)
        }
        let key: Key
        /// nil for a host's.
        var check: LinkCheck?
        var pullRequest: PullRequest?
        var height: CGFloat
    }
    private var listed: [Listed] = []
    /// How the pull requests stand, as their rows say it.
    private var states: [Link: PullRequestState] = [:]
    /// Sizes from the design (A3, 5): the space above a note, a group's heading and each link, and a link's row.
    private static let gap = (note: CGFloat(6), group: CGFloat(10), link: CGFloat(2))
    private static let linkPadding = NSEdgeInsets(top: 7, left: 8, bottom: 7, right: 8)
    private static let lineSpacing: CGFloat = 1
    /// Between a pull request's mark and its lines.
    private static let markGap: CGFloat = 8

    override init(frame: NSRect) {
        super.init(frame: frame)
        let scroll = Chrome.scroller(rows.stack)
        addSubview(scroll)
        scroll.pin(to: self)
        show([])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Lists links, which are newest first, each once. They are listed again when the config changes, as what is
    /// trusted may have.
    /// Not while the panel is hidden, which it is unless the links are picked (#300).
    func show(_ links: [Link]) {
        latest = links
        guard !isHiddenOrHasHiddenAncestor else { return }
        let config = self.config()
        guard shown.map({ $0.links != links || $0.config !== config }) ?? true else { return showStates() }
        shown = (links, config)
        var column = [PanelRow<Row>(key: .title(links.count), inset: Chrome.noteInset) {
            Chrome.panelHeading(Chrome.label(String(localized: "Links in This Session · \(links.count)"),
                                             size: Chrome.smallText, weight: .semibold, color: .secondaryLabelColor))
        }]
        if links.isEmpty {
            column.append(PanelRow(key: .empty, inset: Chrome.noteInset, top: Self.gap.note) {
                Chrome.label(String(localized: "No links yet"), size: Chrome.text, color: .secondaryLabelColor)
            })
        } else {
            column.append(PanelRow(key: .links) { [linkRows] in linkRows })
        }
        rows.show(column)
        list(links, config)
        linkRows.show(listed.map(\.key), arrange: { [weak self] in self?.places(width: $0) ?? [] },
                      make: { [weak self] in self?.view(for: $0) ?? NSView() })
        showStates()
    }

    private func places(width: CGFloat) -> [NSRect] {
        SightView.column(listed.map { row in
            let isHost = row.check == nil
            return (top: isHost ? Self.gap.group : Self.gap.link, inset: isHost ? Chrome.noteInset : 0, height: row.height)
        }, width: width)
    }

    /// Lists the hosts and their links. What stays keeps its height.
    private func list(_ links: [Link], _ config: Config) {
        let repositories = Set(links.compactMap { PullRequest($0.address)?.fullName })
        // Each host once, where its newest link puts it.
        var hosts: [String] = []
        var groups: [String: [(link: Link, check: LinkCheck)]] = [:]
        for link in links {
            let check = config.check(link.address)
            if groups[check.host] == nil { hosts.append(check.host) }
            groups[check.host, default: []].append((link, check))
        }
        let heights = Dictionary(uniqueKeysWithValues: listed.map { ($0.key, $0.height) })
        let kept = Set(links)
        states = states.filter { kept.contains($0.key) }
        listed = hosts.flatMap { host -> [Listed] in
            let members = groups[host] ?? []
            let title = Listed.Key.host(host, count: members.count)
            return [Listed(key: title, height: heights[title] ?? Self.hostLabel(host).intrinsicContentSize.height)]
                + members.map { link, check -> Listed in
                    let pullRequest = PullRequest(link.address), name = pullRequest?.name(among: repositories)
                    let key = Listed.Key.link(link, name: name, config: ObjectIdentifier(config))
                    // A row that stays says what it said, for showStates to change.
                    if let pullRequest, heights[key] == nil {
                        states[link] = PullRequestReads.shared.state(of: pullRequest, now: Date())
                    }
                    return Listed(key: key, check: check, pullRequest: pullRequest,
                                  height: heights[key] ?? height(link, check, name))
                }
        }
    }

    private static func hostLabel(_ host: String) -> NSTextField {
        Chrome.label(host.isEmpty ? String(localized: "Other") : host, size: Chrome.smallText, color: .secondaryLabelColor)
    }

    /// The view of the row at an index of listed. A pull request's is in a place of its own, for a new one to take over once
    /// it stands otherwise.
    private func view(for index: Int) -> NSView {
        let check = listed[index].check
        switch listed[index].key {
        case .host(let host, let count):
            return NSStackView(views: [
                Self.hostLabel(host), Chrome.spacer(),
                Chrome.label("\(count)", size: Chrome.smallText, color: .secondaryLabelColor),
            ])
        case .link(let link, let name, _):
            guard let check else { return NSView() }
            guard name != nil else { return row(link, check, nil) }
            let place = NSView()
            fill(place, link, check, name)
            return place
        }
    }

    /// Makes the rows of the pull requests that stand otherwise than they say again, and only those, as the list can be long.
    private func showStates() {
        var changed = false
        for index in listed.indices {
            guard let pullRequest = listed[index].pullRequest, let check = listed[index].check,
                  case .link(let link, let name, _) = listed[index].key else { continue }
            let state = PullRequestReads.shared.state(of: pullRequest, now: Date())
            guard state != states[link] else { continue }
            states[link] = state
            changed = true
            listed[index].height = height(link, check, name)
            guard let place = linkRows.view(at: index) else { continue }
            // The words that changed fade into the new ones.
            place.wantsLayer = true
            let fade = CATransition()
            fade.duration = Chrome.animation
            place.layer?.add(fade, forKey: "state")
            fill(place, link, check, name)
        }
        if changed { linkRows.arrangeAgain() }
    }

    private func fill(_ place: NSView, _ link: Link, _ check: LinkCheck, _ name: String?) {
        place.subviews.forEach { $0.removeFromSuperview() }
        let filled = row(link, check, name)
        place.addSubview(filled)
        filled.pin(to: place)
    }

    /// Reads how the pull requests listed stand, when that is due. Called every few seconds while the panel shows.
    func readPullRequests() {
        // The newest first.
        PullRequestReads.read((shown?.links ?? []).compactMap { PullRequest($0.address) }) { [weak self] in self?.showStates() }
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        show(latest)
    }

    /// How high the row of the link is, by its two lines.
    private func height(_ link: Link, _ check: LinkCheck, _ name: String?) -> CGFloat {
        let (title, second) = lines(link, check, name)
        return title.intrinsicContentSize.height + Self.lineSpacing + second.intrinsicContentSize.height
            + Self.linkPadding.top + Self.linkPadding.bottom
    }

    /// The two lines of a link's row; for a pull request known to stand somehow, ones that say so.
    private func lines(_ link: Link, _ check: LinkCheck, _ name: String?) -> (title: NSTextField, second: NSTextField) {
        let url = URL(string: link.address)
        let about = url.map(Self.describe) ?? (title: link.address, place: nil)
        let title = Chrome.label(about.title, size: Chrome.largeText)
        if let name, let state = states[link] {
            if !state.title.isEmpty { title.stringValue = state.title }
            title.lineBreakMode = .byTruncatingTail
            return (title, Self.standing(of: name, state))
        }
        // Where it is: a GitHub repository, else the host as written (in its Unicode form for an international one).
        let host = url?.host ?? check.host
        var meta = "\(about.place ?? (check.unicode.isEmpty ? host : check.unicode)) · \(link.seen.formatted(date: .omitted, time: .shortened))"
        if check.verdict == .warn, !check.trusted.isEmpty { meta += " · " + String(localized: "looks like \(check.trusted)") }
        return (title, Chrome.label(meta, size: Chrome.smallText, mono: true,
                                    color: check.verdict == .warn ? Chrome.warning : .secondaryLabelColor))
    }

    /// A link's row; name is a pull request's.
    private func row(_ link: Link, _ check: LinkCheck, _ name: String?) -> NSView {
        let (title, second) = lines(link, check, name)
        var mark: [NSView] = []
        // The failed check's page, which a click opens in place of the link.
        var page: String?
        if name != nil, let state = states[link] {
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
        let open = { [weak self] (address: String) in
            if let self, let window = self.window { LinkOpener.open(address, config: self.config(), window: window) }
        }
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
                if let window = self?.window { LinkOpener.distrust([check.trusted], window: window) }
            }))
        }
        row.menu = ClosureMenu(items)
        return row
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
