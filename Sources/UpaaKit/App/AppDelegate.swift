import AppKit
import Metal
import CoreText
import CUpaaCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The file's language and light or dark mode are put in place here, before the first text and window.
    private var config: Config = {
        let config = Config.load()
        config.applyLanguage()
        NSApp.appearance = config.appearance.flatMap(NSAppearance.init(named:))
        AppDelegate.shareClaudePlugin(config)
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
    /// macOS's notifications, for a program's notification that arrives while upaa is behind other apps (#314).
    private let notifications = Notifications()
    private let keepAwake = KeepAwake()
    /// Tabs closed in any window, for Cmd-Shift-T and File > Recent Tabs, whose menu it fills.
    private(set) lazy var closedTabs = ClosedTabs(days: config.closedTabDays, folder: ClosedTabs.folder)
    /// Points Cmd-+ and Cmd-− added to the config's size.
    private var zoom = 0.0
    /// A newer version's tag (UpdateCheck), its notice shown in every window's toolbar until Later is pressed or a newer
    /// one is found.
    private var update: String? {
        didSet { windows.forEach { $0.update = update } }
    }
    /// The panes open when upaa last quit (or stopped), also by its last window closing (#422), and the Claude Code
    /// sessions not opened again before it (#147), until they are opened again: the button for them shows in every
    /// window's toolbar meanwhile.
    private var lastPanes = AppDelegate.loadPanes() {
        didSet { windows.forEach { $0.lastTabs = lastTabs } }
    }
    private var lastTabs: Int { LastPane.byTab(lastPanes).count }
    /// Rewritten as the panes are read, so that a crash leaves them too (keepPanes). Named after what was kept at first.
    private static let lastPanesKey = "claude-sessions"
    /// The most sessions not opened again that are kept from one launch to the next.
    private static let claudeSessionsLimit = 20
    /// Set once the sessions are kept at quit: AppKit closes the windows after that, which is not closing them by hand.
    private var quitting = false
    /// Update and Restart is installing the release; another press waits for it.
    private(set) var installingUpdate = false
    /// The update is installed and upaa is quitting to open again: the programs that the restart was asked about.
    /// Quitting asks again only about others started since, and opens upaa again once it has quit.
    private var restartingWith: Set<String>?
    /// The Dock icon bounced for a bell since upaa was last the active app; it bounces once until then (#270).
    private var bounced = false
    /// A chime that fires later than this after its hour (the Mac slept through it) is left out.
    private static let chimeLateness: TimeInterval = 60
    private var fontSize: Double { min(Config.fontSizes.upperBound, max(Config.fontSizes.lowerBound, config.fontSize + zoom)) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UpaaApp.bindKeys(config)
        // The windows open at the last quit are back by now, where they were (restoreWindow), unless the system closes
        // windows on quit. Otherwise one window opens where the last one used was; the config's size is for the first
        // launch and for new windows. A folder opened with upaa at launch has its window by now (application(_:open:)).
        if windows.isEmpty {
            guard let window = makeWindow() else {
                NSLog("upaa: failed to start the terminal")
                NSApp.terminate(nil)
                return
            }
            show(window)
        }
        NSApp.servicesProvider = self
        // The other apps' services that take text get the selection (TerminalView.writeSelection).
        NSApp.registerServicesMenuSendTypes([.string], returnTypes: [])
        SecureInput.shared.start()
        SecureInput.shared.automatic = config.autoSecureInput
        watchConfig()
        Timer.scheduledTimer(withTimeInterval: TabbedWindow.readInterval, repeats: true) { [weak self] _ in
            self?.keepPanes()
        }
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
        if config.autoUpdate { checkForUpdate() }
        scheduleChime()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Has the mascots tell the time at the next hour after `after`, and again at each hour after. After a chime it
    /// counts from that hour, so a clock set back a little does not bring the same hour again.
    private func scheduleChime(after: Date = Date()) {
        guard let hour = Calendar.current.nextDate(after: max(after, Date()), matching: DateComponents(minute: 0, second: 0),
                                                   matchingPolicy: .nextTime) else { return }
        let timer = Timer(fire: hour, interval: 0, repeats: false) { [weak self] _ in
            self?.chime(at: hour)
            self?.scheduleChime(after: hour)
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Each window's mascot says the hour in a bubble, with how many tabs Claude waits in, in every window (#262).
    private func chime(at hour: Date) {
        guard config.mascot, config.mascotChime, Date().timeIntervalSince(hour) < Self.chimeLateness else { return }
        let time = Self.hourFormatter.string(from: hour)
        let waiting = windows.map(\.waitingTabs).reduce(0, +)
        let words = switch waiting {
        case 0: String(localized: "It's \(time).")
        case 1: String(localized: "It's \(time). Claude is waiting in a tab.")
        default: String(localized: "It's \(time). Claude is waiting in \(waiting) tabs.")
        }
        windows.forEach { $0.say(words) }
    }

    /// "3 PM", or "15時" in Japanese: the hour as the app's language says it.
    private static let hourFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        formatter.setLocalizedDateFormatFromTemplate("j")
        return formatter
    }()

    /// Puts the folder of the Claude Code plugin with the skill for the upaa command in UPAA_CLAUDE_PLUGIN, which the
    /// panes' shells take from this process's environment, as UPAA_SOCKET. The startup files for zsh and fish pass it
    /// to claude (#255). Unset when the config turns it off (claude-plugin, or claude for all of upaa's Claude Code
    /// parts), and outside the .app, where the folder is not; panes already open keep what they got.
    private static func shareClaudePlugin(_ config: Config) {
        let name = "UPAA_CLAUDE_PLUGIN"
        if config.claude, config.claudePlugin, let path = Bundle.main.path(forResource: "claude-plugin", ofType: nil) {
            setenv(name, path, 1)
        } else {
            unsetenv(name)
        }
    }

    /// The notice opens only from the toolbar's button, also after the check at launch: as a sheet, it would keep the
    /// terminal from the keyboard until it is answered (#187).
    private func checkForUpdate() {
        UpdateCheck.start { [weak self] in self?.update = $0 }
    }

    func applicationWillTerminate(_ notification: Notification) {
        remote.enabled = false
        windows.forEach { $0.keepTabs() }
        keepPanes()
        quitting = true
        if let window = NSApp.orderedWindows.first(where: { $0.delegate is TabbedWindow }) { TabbedWindow.saveFrame(of: window) }
        if restartingWith != nil { UpdateCheck.relaunch() }
    }

    /// The selected tabs are seen now, with their bells.
    func applicationDidBecomeActive(_ notification: Notification) {
        bounced = false
        notifications.clear()
        windows.forEach { $0.seeBell() }
    }

    /// The Dock's badge counts the tabs, in every window, with a bell not seen yet, and a bell that rang while upaa is
    /// not the active app bounces its icon (#270).
    private func showBells(rang: Bool) {
        if rang, !NSApp.isActive, !bounced {
            bounced = true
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
        let alert = TabbedWindow.alert(String(localized: "Quit upaa?"), button: String(localized: "Quit"), running: running)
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

    /// Brings upaa forward with the first pane that matches, in its window and with the keyboard; false when none does.
    @discardableResult
    func show(where matches: (TabbedWindow.PaneEntry) -> Bool) -> Bool {
        guard let pane = windows.flatMap(\.panes).first(where: matches)?.pane else { return false }
        NSApp.activate(ignoringOtherApps: true)
        windows.first { $0.contains(pane) }?.focus(pane)
        return true
    }

    /// The window in front of the others, or else the first one.
    var front: TabbedWindow? {
        NSApp.orderedWindows.lazy.compactMap { $0.delegate as? TabbedWindow }.first ?? windows.first
    }

    /// Cmd-N. Opens a window slightly below and to the right of the current one.
    @objc func newWindow(_ sender: Any?) {
        guard let window = makeWindow() else { return NSSound.beep() }
        show(window)
    }

    /// Puts a new window slightly below and to the right of the current one, or, with none (at launch), where the last
    /// window used was (the first launch: in the middle), and brings it to the front.
    private func show(_ window: NSWindow) {
        if let current = NSApp.keyWindow ?? NSApp.orderedWindows.first(where: { $0 !== window && $0.delegate is TabbedWindow }) {
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: current.frame.minX, y: current.frame.maxY)))
        } else if window.setFrameUsingName(TabbedWindow.frameName) {
            TabbedWindow.keepOnScreen(window)
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Folders and files opened with upaa (#252)

    /// A folder or file opened with upaa from Finder's Open With, the Dock icon or `open -a upaa` (Info.plist's
    /// CFBundleDocumentTypes). A folder opens in a new tab of the front window, or in the first window at launch. A program
    /// or script runs in a new tab in its folder once the user agrees, asked after the launch. Any other file, which
    /// `open -a upaa` can send, opens a tab in its folder: there is nothing to run.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.isFileURL {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                openTerminal(in: url.path, newWindow: false)
            } else if FileManager.default.isExecutableFile(atPath: url.path) {
                DispatchQueue.main.async { [weak self] in self?.run(url.path) }
            } else {
                openTerminal(in: url.deletingLastPathComponent().path, newWindow: false)
            }
        }
    }

    /// Services > New upaa Tab Here, for folders selected in Finder (Info.plist's NSServices).
    @objc func openTab(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        openFolders(from: pasteboard, newWindow: false, error: error)
    }

    /// Services > New upaa Window Here.
    @objc func openWindow(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        openFolders(from: pasteboard, newWindow: true, error: error)
    }

    private func openFolders(from pasteboard: NSPasteboard, newWindow: Bool, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = String(localized: "No folder to open.") as NSString
            return
        }
        for url in urls { openTerminal(in: url.path, newWindow: newWindow) }
    }

    /// A new tab in the folder, in the front window unless newWindow, or else in a new window; nil if it could not start.
    @discardableResult
    private func openTerminal(in folder: String, newWindow: Bool) -> TerminalView? {
        NSApp.activate(ignoringOtherApps: true)
        if !newWindow, let front { return front.openTab(in: folder) }
        guard let terminal = makeTerminal(cwd: folder), let window = makeWindow(first: terminal) else {
            NSSound.beep()
            return nil
        }
        show(window)
        return terminal
    }

    /// Runs the file in a new tab in its folder, once the user agrees: its path is typed into the shell, as Terminal runs a
    /// .command, so that the shell's startup files have set PATH, and the shell stays for its output.
    private func run(_ path: String) {
        // A control character would act as a key while the path is typed.
        guard !path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return NSSound.beep() }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Run “\(TypedText.visible((path as NSString).lastPathComponent))” in a new tab?")
        alert.informativeText = TypedText.visible(path)
        if URL(fileURLWithPath: path).cameFromTheInternet {
            alert.informativeText += "\n\n" + String(localized: "This file came from the internet.")
        }
        alert.addButton(withTitle: String(localized: "Run"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn,
              let terminal = openTerminal(in: (path as NSString).deletingLastPathComponent, newWindow: false) else { return }
        terminal.session.write(TerminalView.shellEscaped(path) + TabbedWindow.enter)
    }

    /// Later, in the update notice: no window shows it again until the next launch.
    @objc func hideUpdate(_ sender: Any?) {
        update = nil
    }

    /// Update and Restart, in the update notice. It asks first, since the restart ends every pane's program, then
    /// installs the release and opens upaa again. A failed install says why and leaves upaa running as it was.
    @objc func installUpdate(_ sender: Any?) {
        guard let tag = update, !installingUpdate else { return }
        let running = windows.flatMap(\.running)
        let title = String(localized: "Update and Restart")
        let alert = TabbedWindow.alert(String(localized: "Update and restart upaa?"), button: title, running: running)
        if running.isEmpty {
            alert.informativeText = String(localized: "Every tab closes, and upaa opens again in the new version.")
        }
        guard alert.runModal() == .alertFirstButtonReturn, !installingUpdate else { return }
        installingUpdate = true
        let button = sender as? NSButton
        button?.isEnabled = false
        button?.title = String(localized: "Updating…")
        UpdateCheck.install(tag) { [weak self] failure in
            self?.installingUpdate = false
            guard let failure else {
                self?.restartingWith = Set(running)
                // The notice goes first: AppKit does not quit while a window has a sheet, and the notice is one. The new
                // version is installed, so it is not shown again if the quit is kept back either.
                self?.update = nil
                return NSApp.terminate(nil)
            }
            button?.isEnabled = true
            button?.title = title
            let alert = NSAlert()
            alert.messageText = String(localized: "The update failed")
            alert.informativeText = failure
            alert.runModal()
        }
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

    /// About upaa, the system's panel with a line under the version that says whether a newer one is out. While the check
    /// is on, it asks GitHub each time it opens, and puts the answer in the panel while it is still open.
    @objc func showAbout(_ sender: Any?) {
        guard UpdateCheck.enabled, config.autoUpdate else {
            return NSApp.orderFrontStandardAboutPanel(options: [.version: Self.build])
        }
        showAbout(line: String(localized: "Checking for a new version…"), color: .secondaryLabelColor)
        // The panel, which the system makes key. upaa's own windows are not panels, so if one is still key, the answer
        // is not shown rather than opening About again after it was closed.
        let panel = NSApp.keyWindow as? NSPanel
        UpdateCheck.fetch { [weak self] tag, known in
            guard let self else { return }
            // As the toolbar's check does: a version already announced is not shown again, so Later keeps it away, and
            // nothing is shown once the check is turned off.
            if let tag, tag != known, upaa_version_is_newer(tag), config.autoUpdate { update = tag }
            guard panel?.isVisible == true else { return }
            switch tag {
            case let tag? where upaa_version_is_newer(tag):
                showAbout(line: String(localized: "\(tag) is available"), color: .systemOrange)
            case .some: showAbout(line: String(localized: "This is the latest version"), color: .systemGreen)
            case nil: showAbout(line: String(localized: "Could not check for a new version"), color: .secondaryLabelColor)
            }
        }
    }

    private func showAbout(line: String, color: NSColor) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        NSApp.orderFrontStandardAboutPanel(options: [.version: Self.build, .credits: NSAttributedString(string: line, attributes: [
            .font: NSFont.systemFont(ofSize: Chrome.smallText), .foregroundColor: color, .paragraphStyle: paragraph,
        ])])
    }

    /// The build in parentheses after the version, such as "20261204 · a1b2c3d": the date and short hash of the commit
    /// it was built from, which scripts/build-app.sh puts into Info.plist.
    private static let build = ["CFBundleVersion", "UpaaCommit"]
        .compactMap { Bundle.main.object(forInfoDictionaryKey: $0) as? String }.joined(separator: " · ")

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
        // The check turned on in Settings shows only the toolbar's button; turned off, no window tells of an update.
        let checkNow = new.autoUpdate && !config.autoUpdate
        config = new
        NSApp.appearance = config.appearance.flatMap(NSAppearance.init(named:))
        if checkNow { checkForUpdate() }
        if !config.autoUpdate {
            UpdateCheck.stop()
            update = nil
        }
        remote.enabled = config.remoteControl
        SecureInput.shared.automatic = config.autoSecureInput
        Self.shareClaudePlugin(config)
        closedTabs.days = config.closedTabDays
        for terminal in terminals.allObjects {
            terminal.session.config = config
            terminal.session.setColors(dark: terminal.effectiveAppearance.isDark)
        }
        UpaaApp.bindKeys(config)
        // Each window puts the mascot in one of its panes, or in none when it is turned off.
        for window in windows {
            window.refresh()
            window.showKeys(config)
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
        for window in windows { window.problems = problems.map(\.text) }
    }

    /// Puts the font in every open terminal, which steps its window's size by the new cell (TerminalView.fontChanged).
    private func applyFont() {
        for cache in caches.values where !cache.setFont(name: fontFamily, size: fontSize) {
            fontMissing = true
        }
        for terminal in terminals.allObjects { terminal.fontChanged() }
    }

    /// A window sized for the config's columns and rows, with one tab: the terminal given, or else a new one.
    private func makeWindow(first: TerminalView? = nil) -> NSWindow? {
        guard let terminal = first ?? makeTerminal() else { return nil }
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
            [weak self] cwd, screen in self?.makeTerminal(cwd: cwd, screen: screen)
        }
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
            showBells(rang: false)
            followClaude()
        }
        tabs.onBells = { [weak self] in
            self?.showBells(rang: $0)
            self?.followClaude()
        }
        tabs.onNotice = { [weak self] tab, words, pane in
            if self?.config.notifications == true { self?.notifications.post(title: tab, body: words, pane: pane.session.pid) }
        }
        tabs.problems = problems.map(\.text)
        tabs.update = update
        tabs.lastTabs = lastTabs
        windows.append(tabs)
        return window
    }

    /// Keeps the Mac awake while Claude Code works in a pane of any window, when the config asks for it (#373). Called as
    /// the tabs are brought up to date, which a change of the config does too, and when a window closes.
    private func followClaude() {
        keepAwake.follow(config.claude && config.claudeKeepAwake ? windows.flatMap(\.claudeStatuses) : [])
    }

    /// The panes the last quit kept. Each session is typed into a shell when opened, which lets only a session ID's own shape
    /// through (ClaudeCode.command).
    private static func loadPanes() -> [LastPane] {
        let saved = UserDefaults.standard.array(forKey: lastPanesKey) as? [[String: String]] ?? []
        return saved.compactMap(LastPane.init(entries:))
    }

    /// The sessions running in any window, or waiting for their turn to open again.
    private var runningSessions: Set<String> { Set(windows.flatMap { $0.lastPanes() }.compactMap(\.session)) }

    /// File > Open Past Claude Session, as a sheet on the key window (or the window of the sheet that is key), leaving out
    /// the sessions running in any window.
    @objc func showPastClaudeSessions(_ sender: Any?) {
        let key = NSApp.keyWindow.map { $0.sheetParent ?? $0 }
        guard let window = (key?.delegate as? TabbedWindow) ?? windows.first else { return NSSound.beep() }
        window.showPastClaudeSessions(running: runningSessions)
    }

    /// The toolbar's button for them, and File > Reopen Tabs from Last Time: they open in the key window, split as they
    /// were and with their screens, but for the sessions running again already; their Claude Codes start one at a time
    /// (TabbedWindow.reopenTabs).
    @objc func reopenLastTabs(_ sender: Any?) {
        guard let window = (NSApp.keyWindow?.delegate as? TabbedWindow) ?? windows.first else { return NSSound.beep() }
        let reopening = LastPane.left(of: lastPanes, running: runningSessions,
                                      exists: FileManager.default.fileExists(atPath:))
        lastPanes = []
        guard !reopening.isEmpty else { return NSSound.beep() }
        window.reopenTabs(reopening.map { panes in
            // Taken out of File > Recent Tabs with its screens, so that the tab does not open from there as well.
            guard let id = panes[0].tab.flatMap(UUID.init(uuidString:)), let screens = closedTabs.take(id)?.screens else { return panes }
            return panes.map { $0.with(screens) }
        })
    }

    /// Keeps the panes for the next launch, with those offered. It runs as the panes are read, when a window closes and at
    /// quit, so the next launch offers what was open last however upaa stopped.
    private func keepPanes() {
        guard !quitting else { return }
        let kept = panesToKeep(in: windows).map(\.entries)
        guard UserDefaults.standard.array(forKey: Self.lastPanesKey) as? [[String: String]] != kept else { return }
        UserDefaults.standard.set(kept, forKey: Self.lastPanesKey)
    }

    /// What the next launch offers with these windows open. One with only its empty tab, as a launch opens it, has nothing
    /// to offer: kept, there would be one more at each launch.
    private func panesToKeep(in windows: [TabbedWindow]) -> [LastPane] {
        let open = windows.filter { !$0.isBlank }.flatMap { $0.lastPanes() }
        return LastPane.kept(open: open, offered: LastPane.left(of: lastPanes, running: Set(open.compactMap(\.session))),
                             limit: Self.claudeSessionsLimit)
    }

    /// A terminal view with its own shell, started in cwd (nil for the home directory) below screen (VT sequences).
    /// It draws at the main screen's scale until it is in a window, then at that window's (TerminalView.cacheForScale).
    private func makeTerminal(cwd: String? = nil, screen: [UInt8] = []) -> TerminalView? {
        guard let cache = cache(scale: Double(NSScreen.main?.backingScaleFactor ?? 2)),
              // The window's card behind the terminal has its default background, so the terminal draws none. The
              // window turns the mascot on in one of its panes (TabbedWindow.refresh).
              let renderer = Renderer(cache: cache, backgroundOpacity: 0),
              let session = TerminalSession(
                  cols: UInt16(config.cols), rows: UInt16(config.rows), cwd: cwd, screen: screen, config: config)
        else { return nil }
        let view = TerminalView(session: session, renderer: renderer)
        view.cacheForScale = { [weak self] in self?.cache(scale: $0) }
        terminals.add(view)
        return view
    }

    /// The font, atlas and pipelines for screens of scale, made the first time a pane is on one.
    private func cache(scale: Double) -> RenderCache? {
        if let cache = caches[scale] { return cache }
        func makeCache(device: MTLDevice) -> RenderCache? {
            try? RenderCache(device: device, fontName: fontFamily, fontSize: fontSize, scale: scale)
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
    /// File > Reopen Tabs from Last Time is off with none, and File > Close with no window to close.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(closePane(_:)) { return NSApp.keyWindow?.styleMask.contains(.closable) == true }
        return item.action != #selector(reopenLastTabs(_:)) || !lastPanes.isEmpty
    }
}

extension AppDelegate: NSWindowRestoration {
    /// The system brings back a window that was open at the last quit: a new window with one tab, which is then put
    /// where that window was, at its size, and full screen if it was (didDecodeRestorableState).
    static func restoreWindow(withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder,
                              completionHandler: @escaping (NSWindow?, Error?) -> Void) {
        completionHandler((NSApp.delegate as? AppDelegate)?.makeWindow(), nil)
    }
}
