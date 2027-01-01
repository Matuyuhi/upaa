import AppKit
import Metal
import CoreText

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The file's language and light or dark mode are put in place here, before the first text and window.
    private(set) var config: Config = {
        let config = Config.load()
        config.applyLanguage(in: .standard, domain: Bundle.main.bundleIdentifier ?? "")
        NSApp.appearance = config.appearance.flatMap(NSAppearance.init(named:))
        AppDelegate.shareWithClaude(config)
        return config
    }()
    private lazy var fontFamily = config.fontFamily
    /// The config's font could not be found, so a terminal kept its font or took the default.
    private var fontMissing = false
    /// What in the config could not be used, shown in every window's footer and in Settings.
    private var problems: [(key: String, text: String)] {
        config.problems + (fontMissing ? [("font-family", String(localized: "Font not found: \(config.fontFamilies[0])"))] : [])
    }
    /// AppKit does not keep a window alive by itself, so open windows are held here until they close.
    private(set) var windows: [TabbedWindow] = []
    /// Every open terminal, for a change of font.
    private let terminals = NSHashTable<TerminalView>.weakObjects()
    /// The font, glyph atlas and Metal pipelines, one for each screen scale, shared by every pane (#133).
    private var caches: [Double: RenderCache] = [:]
    private var settings: SettingsWindow?
    private var licenses: LicensesWindow?
    private var watchers: [DispatchSourceFileSystemObject] = []
    /// The socket the upaa command reaches the app through from a pane, open while the config turns it on. Made with
    /// the delegate, so that the panes' shells get its path from the first one on.
    private let remote = RemoteControl()
    /// The socket for the questions of the ssh's that Claude Code runs, made with the delegate for the same reason.
    private let askpass = AskpassServer()
    /// macOS's notifications, for a program's notification that arrives while upaa is behind other apps (#314).
    private let notifications = Notifications()
    private let keepAwake = KeepAwake()
    /// Tabs closed in any window, for Cmd-Shift-T and File > Recent Tabs, whose menu it fills.
    private(set) lazy var closedTabs = ClosedTabs(days: config.closedTabDays, folder: ClosedTabs.folder,
                                                  openElsewhere: AppDelegate.keptPanes.tabsOfOthers)
    private(set) lazy var openScreens = OpenScreens(in: closedTabs)
    /// Points Cmd-+ and Cmd-− added to the config's size.
    private var zoom = 0.0
    /// The newer version, if there is one: its notice shows in every window's toolbar, and the app menu installs it.
    var update = UpdateState(canInstall: UpdateCheck.canInstall) {
        didSet { windows.forEach { $0.update = update } }
    }
    /// Sees a version that `upaa update` installs in a terminal, while the check is on.
    var installedVersion: InstalledVersion?
    /// The panes open when upaa last quit (or stopped), also by its last window closing (#422), and the Claude Code
    /// sessions not opened again before it (#147), until they are opened again: the button for them shows in every
    /// window's toolbar meanwhile. Each session is typed into a shell when opened, which lets only a session ID's own shape
    /// through (ClaudeCode.command).
    var lastPanes = AppDelegate.keptPanes.takeOver() {
        didSet { windows.forEach { $0.toolbar.lastTabs = lastTabs } }
    }
    private var lastTabs: Int { LastPane.byTab(lastPanes).count }
    /// When their Claude Codes start.
    private(set) lazy var resumeTurns = ResumeTurns(gap: AppDelegate.claudeSessionGap) { [weak self] in self?.resumeNext() }
    /// The alert that says why a pane could not open, while it shows (say).
    weak var startFailure: NSAlert?
    /// Why the system could not bring back one of the windows from the last quit.
    private var restoreFailure: Error?
    /// Set once the sessions are kept at quit: AppKit closes the windows after that, which is not closing them by hand.
    private(set) var quitting = false
    /// The update is installed and upaa is quitting to open again: the programs that the restart was asked about.
    /// Quitting asks again only about others started since, and opens upaa again once it has quit.
    var restartingWith: Set<String>?
    private var dockBounce = DockBounce()
    private var fontSize: Double { min(Config.fontSizes.upperBound, max(Config.fontSizes.lowerBound, config.fontSize + zoom)) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UpaaApp.bindKeys(config)
        // The windows open at the last quit are back by now, where they were (restoreWindow), unless the system closes
        // windows on quit. Otherwise one window opens where the last one used was; the config's size is for the first
        // launch and for new windows. A folder opened with upaa at launch has its window by now (application(_:open:)).
        if windows.isEmpty {
            do {
                show(try makeWindow())
            } catch {
                say(StartFailure.newWindow, because: error, on: nil)
                NSApp.terminate(nil)
                return
            }
        } else if let restoreFailure {
            say(StartFailure.reopenWindow, because: restoreFailure, on: front?.window)
        }
        NSApp.servicesProvider = self
        // The other apps' services that take text get the selection (TerminalView.writeSelection).
        NSApp.registerServicesMenuSendTypes([.string], returnTypes: [])
        SecureInput.shared.start()
        SecureInput.shared.automatic = config.autoSecureInput
        watchConfig()
        let keeping = [
            Timer(timeInterval: TabbedWindow.readInterval, repeats: true) { [weak self] _ in self?.keepPanes() },
            Timer(timeInterval: OpenScreens.interval, repeats: true) { [weak self] _ in self?.keepScreens() },
        ]
        // Also while an alert or a menu is open, which may stay so until upaa crashes (#763).
        keeping.forEach { RunLoop.main.add($0, forMode: .common) }
        // A font installed or removed while upaa runs can change the fallbacks, so the glyphs are drawn again.
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name(kCTFontManagerRegisteredFontsChangedNotification as String), object: nil,
            queue: .main) { [weak self] _ in self?.reloadFont() }
        remote.windows = { [weak self] in self?.windows ?? [] }
        closedTabs.onTake = { [weak self] tab, screens in
            guard let self else { return }
            lastPanes = LastPane.offered(lastPanes, without: tab, screens: screens)
        }
        notifications.onOpen = { [weak self] shell in self?.show { $0.pane.session.pid == shell } }
        remote.enabled = config.remoteControl
        askpass.windows = remote.windows
        askpass.enabled = config.claude
        if config.autoUpdate { checkForUpdate() }
        scheduleChime()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Puts the folder of the Claude Code plugin with the skill for the upaa command in UPAA_CLAUDE_PLUGIN, and the program
    /// that asks ssh's questions in UPAA_ASKPASS, which the panes' shells take from this process's environment, as
    /// UPAA_SOCKET. The startup files for zsh and fish pass them to claude (#255, #540). Unset when the config turns them off
    /// (claude-plugin, or claude for all of upaa's Claude Code parts), and outside the .app, where they are not; panes
    /// already open keep what they got.
    private static func shareWithClaude(_ config: Config) {
        let shared = [
            "UPAA_CLAUDE_PLUGIN": config.claudePlugin ? Bundle.main.path(forResource: "claude-plugin", ofType: nil) : nil,
            Askpass.programVariable: Bundle.main.path(forResource: Askpass.name, ofType: nil, inDirectory: "bin"),
        ]
        for (name, path) in shared {
            if config.claude, let path { setenv(name, path, 1) } else { unsetenv(name) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        remote.enabled = false
        askpass.enabled = false
        windows.forEach { $0.keepTabs() }
        closedTabs.follow(open: [])
        Self.keptPanes.keep(panesToKeep(in: windows), quitting: true)
        quitting = true
        if let window = NSApp.orderedWindows.first(where: { $0.delegate is TabbedWindow }) { WindowFrame.save(of: window) }
        if restartingWith != nil { UpdateCheck.relaunch() }
    }

    /// The selected tabs are seen now, with their bells.
    func applicationDidBecomeActive(_ notification: Notification) {
        dockBounce.seen()
        notifications.clear()
        windows.forEach { $0.seeBell() }
    }

    /// The Dock's badge counts the tabs, in every window, with a bell not seen yet, and its icon bounces for a call
    /// (DockBounce).
    private func showBells(for call: DockCall? = nil) {
        if let call, dockBounce.bounces(for: call, active: NSApp.isActive) {
            NSApp.requestUserAttention(.informationalRequest)
        }
        let count = windows.map(\.bells).reduce(0, +)
        NSApp.dockTile.badgeLabel = count == 0 ? nil : String(count)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// Cmd-Q asks first while a program runs in one of the panes.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = windows.flatMap(\.running)
        guard !running.isEmpty, !(restartingWith.map { Set(running).isSubset(of: $0) } ?? false) else { return .terminateNow }
        let alert = EndingAlert.make(String(localized: "Quit upaa?"), button: String(localized: "Quit"), running: running)
        guard alert.runModal() == .alertFirstButtonReturn else {
            // A restart kept back here is not one any more: a later quit does not open upaa again.
            restartingWith = nil
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// Brings upaa forward with the first pane that matches, if one does, in its window and with the keyboard.
    func show(where matches: (TabbedWindow.PaneEntry) -> Bool) {
        guard let pane = windows.flatMap(\.panes).first(where: matches)?.pane else { return }
        NSApp.activate(ignoringOtherApps: true)
        windows.first { $0.contains(pane) }?.focus(pane)
    }

    /// The window in front of the others, or else the first one.
    var front: TabbedWindow? {
        NSApp.orderedWindows.lazy.compactMap { $0.delegate as? TabbedWindow }.first ?? windows.first
    }

    /// Cmd-N, and the Dock's menu, which leaves another app in front. Opens a window slightly below and to the right of the
    /// current one.
    @objc func newWindow(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        do { show(try makeWindow()) } catch { say(StartFailure.newWindow, because: error, on: front?.window) }
    }

    /// Puts a new window slightly below and to the right of the current one, or, with none (at launch), where the last
    /// window used was (the first launch: in the middle), and brings it to the front.
    func show(_ window: NSWindow) {
        if let current = NSApp.keyWindow ?? NSApp.orderedWindows.first(where: { $0 !== window && $0.delegate is TabbedWindow }) {
            window.cascade(from: current)
        } else if window.setFrameUsingName(WindowFrame.name) {
            WindowFrame.keepOnScreen(window)
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    /// Cmd-,.
    @objc func showSettings(_ sender: Any?) {
        let settings = settings ?? SettingsWindow(config: config, problems: problems) { [weak self] key, values, entry in
            self?.save { try Config.save(key, values, entry: entry) }
        }
        self.settings = settings
        settings.showWindow(nil)
    }

    /// File > Close (Cmd-W) in a window without panes, such as Settings. A terminal's window takes it first (TabbedWindow).
    @objc func closePane(_ sender: Any?) {
        NSApp.keyWindow?.performClose(sender)
    }

    /// Licenses, in the app menu.
    @objc func showLicenses(_ sender: Any?) {
        let licenses = licenses ?? LicensesWindow()
        self.licenses = licenses
        licenses.showWindow(nil)
    }

    /// Cmd-+, Cmd-− and Cmd-0. They change the size in every window until upaa quits, without touching the config file.
    @objc func biggerFont(_ sender: Any?) { zoom(by: 1) }
    @objc func smallerFont(_ sender: Any?) { zoom(by: -1) }
    @objc func defaultFontSize(_ sender: Any?) { zoom(by: -zoom) }

    private func zoom(by points: Double) {
        let size = min(Config.fontSizes.upperBound, max(Config.fontSizes.lowerBound, fontSize + points))
        guard size != fontSize else { return }
        zoom = size - config.fontSize
        applyFont()
    }

    /// Saves a change from Settings to the config file. The file's change puts it in the windows.
    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            if let window = settings?.window { NSAlert(error: error).beginSheetModal(for: window) }
            return
        }
        configChanged()
    }

    /// Watches the config file, its folder (an editor may save by replacing the file) and the folder above it (for a
    /// folder made later). Each source is made again after a change, since the file it was opened on may be gone.
    private func watchConfig() {
        watchers.forEach { $0.cancel() }
        let file = Config.fileURL.resolvingSymlinksInPath()
        watchers = [file, file.deletingLastPathComponent(), file.deletingLastPathComponent().deletingLastPathComponent()]
            .compactMap { url in
                let descriptor = open(url.path, O_EVTONLY)
                guard descriptor >= 0 else { return nil }
                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename], queue: .main)
                source.setEventHandler { [weak self] in self?.configChanged() }
                source.setCancelHandler { close(descriptor) }
                source.resume()
                return source
            }
    }

    /// Reads the config file again and puts what it says in every window and in Settings.
    private func configChanged() {
        watchConfig()
        let new = Config.load()
        guard new.text != config.text else { return }
        // A size chosen in the settings or written in the file is the size to show, not one to add Cmd-+/- to.
        if new.fontSize != config.fontSize { zoom = 0 }
        // The check turned on in Settings shows only the toolbar's button; turned off, no window tells of an
        // update, but for one being installed, whose notice stays for another try if it fails.
        let checkNow = new.autoUpdate && !config.autoUpdate
        config = new
        NSApp.appearance = config.appearance.flatMap(NSAppearance.init(named:))
        if checkNow { checkForUpdate() }
        if !config.autoUpdate {
            UpdateCheck.stop()
            installedVersion = nil
            update.forget()
        }
        remote.enabled = config.remoteControl
        askpass.enabled = config.claude
        SecureInput.shared.automatic = config.autoSecureInput
        Self.shareWithClaude(config)
        closedTabs.days = config.closedTabDays
        for terminal in terminals.allObjects {
            terminal.session.config = config
            terminal.session.setColors(dark: terminal.effectiveAppearance.isDark)
        }
        UpaaApp.bindKeys(config)
        // Each window puts the mascot in one of its panes, or in none when it is turned off.
        for window in windows {
            window.refresh()
            window.showKeys()
        }
        for window in NSApp.windows where window.delegate is TabbedWindow {
            window.appearance = config.backgroundIsDark.map { NSAppearance(named: $0 ? .darkAqua : .aqua)! }
            // The window's colors come from config when drawn, so draw them again.
            var views = window.contentView.map { [$0] } ?? []
            while let view = views.popLast() {
                view.needsDisplay = true
                views += view.subviews
            }
        }
        reloadFont()
        settings?.show(config: config, problems: problems)
    }

    /// Finds the config's font again (it may be installed by now) and puts it in every terminal.
    private func reloadFont() {
        fontFamily = config.fontFamily
        fontMissing = false
        applyFont()
        for window in windows { window.footer.problems = problems.map(\.text) }
    }

    /// Puts the font in every open terminal, which steps its window's size by the new cell (TerminalView.fontChanged).
    private func applyFont() {
        for cache in caches.values where !cache.setFont(name: fontFamily, size: fontSize) {
            fontMissing = true
        }
        for terminal in terminals.allObjects { terminal.fontChanged() }
    }

    /// A window sized for the config's columns and rows, with one tab: the terminal given, or else a new one.
    /// Throws a StartFailure.
    func makeWindow(first: TerminalView? = nil) throws -> NSWindow {
        let terminal = try first ?? makeTerminal()
        let renderer = terminal.renderer
        let pixels = renderer.pixelSize(cols: config.cols, rows: config.rows)
        let scale = renderer.cache.scale
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: NSSize(width: Double(pixels.width) / scale, height: Double(pixels.height) / scale)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        // The system keeps where it is, to bring it back at the next launch.
        window.identifier = NSUserInterfaceItemIdentifier("terminal")
        window.restorationClass = Self.self
        // Without a picture of it, which the system would show until upaa has drawn the window again. Taking one leaves a
        // bitmap of the window's size in memory (52 MiB on a 5K screen, #371).
        window.disableSnapshotRestoration()
        // Make the size change in steps of one cell.
        window.contentResizeIncrements = renderer.cache.cellPoints
        // A background the config names sets light or dark mode for the whole window; otherwise the system's does.
        if let dark = config.backgroundIsDark { window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
        // The window's ground is drawn as translucent as the config says, over what is behind the window.
        window.isOpaque = false
        window.backgroundColor = .clear
        let tabs = TabbedWindow(window: window, first: terminal, config: { [weak self] in self?.config ?? Config() },
                                closed: closedTabs) {
            [weak self] cwd, screen in
            guard let self else { throw StartFailure.other }
            return try makeTerminal(cwd: cwd, screen: screen)
        }
        tabs.onStartFailure = { [weak self, weak window] title, error in self?.say(title, because: error, on: window) }
        // The last window closing ends upaa, so its tabs are kept as at a quit (#422); if upaa stays, for Settings that is
        // still open, the next window offers them. Those of another window were closed by hand, but the sessions from last
        // time that they had not opened yet are offered again.
        tabs.onClose = { [weak self, weak tabs] in
            guard let self, let tabs else { return }
            windows.removeAll { $0 === tabs }
            if !quitting {
                lastPanes = windows.isEmpty ? panesToKeep(in: [tabs]) : tabs.lastPanes(waitingOnly: true) + lastPanes
            }
            keepPanes()
            showBells()
            followClaude()
        }
        tabs.onBells = { [weak self] in
            self?.showBells(for: $0)
            self?.followClaude()
        }
        tabs.onNotice = { [weak self] tab, words, pane in
            if self?.config.notifications == true { self?.notifications.post(title: tab, body: words, pane: pane.session.pid) }
        }
        tabs.onResume = { [weak self] in self?.resumeTurns.started() }
        // One that the system brings back takes the number it had after this (didDecodeRestorableState).
        let taken = Set(windows.map(\.number))
        tabs.number = (0...taken.count).first { !taken.contains($0) }!
        tabs.footer.problems = problems.map(\.text)
        tabs.update = update
        tabs.toolbar.lastTabs = lastTabs
        windows.append(tabs)
        return window
    }

    /// Keeps the Mac awake while Claude Code works in a pane of any window, when the config asks for it (#373), and has
    /// every window show how many tabs it waits in. Called as the tabs are brought up to date, which a change of the
    /// config does too, and when a window closes.
    private func followClaude() {
        keepAwake.follow(config.claude && config.claudeKeepAwake ? windows.flatMap(\.claudeStatuses) : [])
        let waiting = waitingTabs.count
        windows.forEach { $0.waitingCount = waiting }
    }

    /// A terminal view with its own shell, started in cwd (nil for the home directory) below screen (VT sequences).
    /// It draws at the main screen's scale until it is in a window, then at that window's (TerminalView.cacheForScale).
    /// Throws a StartFailure.
    func makeTerminal(cwd: String? = nil, screen: [UInt8] = []) throws -> TerminalView {
        guard let cache = cache(scale: Double(NSScreen.main?.backingScaleFactor ?? 2)),
              // The window's card behind the terminal has its default background, so the terminal draws none. The
              // window turns the mascot on in one of its panes (TabbedWindow.refresh).
              let renderer = Renderer(cache: cache, backgroundOpacity: 0)
        else { throw StartFailure.other }
        let session = try TerminalSession(
            cols: UInt16(config.cols), rows: UInt16(config.rows), cwd: cwd, screen: screen, config: config)
        let view = TerminalView(session: session, renderer: renderer)
        view.cacheForScale = { [weak self] in self?.cache(scale: $0) }
        terminals.add(view)
        return view
    }

    /// The font, atlas and pipelines for screens of scale, made the first time a pane is on one.
    private func cache(scale: Double) -> RenderCache? {
        if let cache = caches[scale] { return cache }
        func makeCache(device: MTLDevice) -> RenderCache? {
            try? RenderCache(device: device, fontName: fontFamily, fontSize: fontSize, scale: scale, shaders: .main)
        }
        guard let device = MTLCreateSystemDefaultDevice(),
              let cache = makeCache(device: device) ?? {
                  fontMissing = true
                  fontFamily = Config().fontFamily
                  return makeCache(device: device)
              }()
        else { return nil }
        caches[scale] = cache
        return cache
    }
}

extension AppDelegate: NSMenuItemValidation {
    /// File > Reopen Tabs from Last Time and Choose from Recent Tabs are off with none, File > Close with no window to close,
    /// Window > Show Next Waiting Tab with none to go to, and Update and Restart with no newer version that this copy can
    /// install, and while it is being installed. That one's title says what is left to do, as the notice's button does.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(closePane(_:)) { return NSApp.keyWindow?.styleMask.contains(.closable) == true }
        if item.action == #selector(showNextWaitingTab(_:)) { return nextWaitingPane != nil }
        if item.action == #selector(installUpdate(_:)) {
            item.title = update.installing ? String(localized: "Updating…")
                : update.needsOnlyRestart ? String(localized: "Restart upaa…") : String(localized: "Update and Restart…")
            return update.installable != nil
        }
        if item.action == #selector(chooseRecentTabs(_:)) { return hasRecentTabs }
        return item.action != #selector(reopenLastTabs(_:)) || !lastPanes.isEmpty
    }
}

extension AppDelegate: NSWindowRestoration {
    /// The system brings back a window that was open at the last quit: a new window with one tab, which is then put
    /// where that window was, at its size, and full screen if it was (didDecodeRestorableState). Why one could not open is
    /// said once all are back (applicationDidFinishLaunching).
    static func restoreWindow(withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder,
                              completionHandler: @escaping (NSWindow?, Error?) -> Void) {
        let app = NSApp.delegate as? AppDelegate
        do {
            completionHandler(try app?.makeWindow(), nil)
        } catch {
            app?.restoreFailure = error
            completionHandler(nil, error)
        }
    }
}
