import AppKit

/// The right panel, as a column of the window's split view. It holds two views, one of them hidden: the changed files of the
/// focused pane's git repository (Cmd-J), and the web addresses that the tab's panes printed (Shift-Cmd-J).
final class SidePanel {
    let changes = ChangesPanel()
    private let links = LinksPanel()
    /// Holds the two views.
    private let views = NSView()
    let item: NSSplitViewItem
    /// Whether it was open at the last resize, to tell when dragging its divider opens it.
    private var wasOpen = false
    /// How far its divider widens it.
    private static let maxWidth: CGFloat = 480

    var isOpen: Bool { !item.isCollapsed }
    /// Whether the links are the view shown, or while the panel is hidden, the one it opens with; else the changes are.
    private(set) var showsLinks = false {
        didSet {
            links.isHidden = !showsLinks
            changes.isHidden = showsLinks
        }
    }

    init(config: @escaping () -> Config) {
        changes.editor = { config().editor }
        links.config = config
        for view in [changes, links] {
            views.addSubview(view)
            view.pin(to: views)
        }
        links.isHidden = true
        if #available(macOS 14.0, *) {
            item = NSSplitViewItem(inspectorWithViewController: Self.controller(views))
        } else {
            item = NSSplitViewItem(viewController: Self.controller(views))
            item.canCollapse = true
        }
        item.minimumThickness = Chrome.sidePanelWidth
        item.maximumThickness = Self.maxWidth
        item.isCollapsed = true
    }

    /// A controller whose view holds content inside its safe area (below the toolbar), inset on the other sides.
    private static func controller(_ content: NSView) -> NSViewController {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: Chrome.sidePanelWidth, height: Chrome.startSize.height))
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Chrome.sideInset),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Chrome.sideInset),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    /// Shows the links or the changes, or hides the panel if it shows them, as AppKit animates a split view's panel; the
    /// panes beside it keep their grids while it slides (TerminalView.gridHolds). Returns whether the open panel went from one
    /// view to the other.
    func toggle(links: Bool, beside panes: [TerminalView]) -> Bool {
        if isOpen, showsLinks != links {
            // One view fades into the other.
            views.wantsLayer = true
            let fade = CATransition()
            fade.duration = Chrome.animation
            views.layer?.add(fade, forKey: "switch")
            showsLinks = links
            return true
        }
        let closing = isOpen
        showsLinks = links
        panes.forEach { $0.gridHolds += 1 }
        NSAnimationContext.runAnimationGroup({ _ in item.animator().isCollapsed = closing }) {
            panes.forEach { $0.gridHolds -= 1 }
        }
        return false
    }

    /// Whether it opened since the last call, for each resize.
    func hasOpened() -> Bool {
        defer { wasOpen = isOpen }
        return isOpen && !wasOpen
    }

    /// Does not show a view the config turns off (changes-panel, links-panel). Open on one, it closes at once, not sliding,
    /// so the other view does not show in it on the way, and opens next with the other view, if that is on.
    func follow(_ config: Config) {
        guard showsLinks ? !config.linksPanel : !config.changesPanel else { return }
        if isOpen { item.isCollapsed = true }
        if config.changesPanel || config.linksPanel { showsLinks.toggle() }
    }

    /// Reads what the open panel shows: the git state of the directory, or how the links' pull requests stand.
    func read(_ directory: @autoclosure () -> String?) {
        guard isOpen else { return }
        if showsLinks { links.readPullRequests() } else { changes.refresh(directory: directory()) }
    }

    func list(_ printed: [Link]) {
        links.show(Self.newestFirst(printed))
    }

    /// The links that a tab's panes printed, newest first. One printed in two panes is listed once, from when it first came.
    static func newestFirst(_ printed: [Link]) -> [Link] {
        var listed = Set<String>()
        return printed.sorted { $0.seen < $1.seen }.filter { listed.insert($0.address).inserted }.reversed()
    }
}
