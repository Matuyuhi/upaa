import AppKit
import CUpaaCore

/// Entry point of the app. The executable (Sources/upaa/main.swift) calls only this.
///
/// Started as upaa-askpass, it asks a question of ssh's and nothing else (Askpass).
///
/// Arguments:
///   list, focus, new-tab, split, color, notify, wait, read, close, send ...
///                                        From a pane, act on the app's tabs and panes (RemoteControl)
///   -h, --help                           Print how to use the upaa command and exit
///   -v, --version                        Print the version and exit
///   --snapshot <png> [--command <command>] [--input <string>]
///                                        Send a string to the shell (or to --command if given), write the resulting screen to a PNG, and exit
///   --compare-png <baseline> <current>
///                                        Compare two PNGs. Fail if any pixel differs clearly (Snapshot.difference)
///   --bench-headless <file> [--max-frame-ms <ms>] [--min-mb-per-s <MB/s>]
///                                        Without a window, measure how fast the file is cat'ed and how long one frame takes to build. Fail if outside the upper or lower limit
public enum UpaaApp {
    /// The start of the argument that older macOS adds when Finder or the Dock opens an app (-psn_0_12345).
    private static let processSerialNumber = "-psn_"

    public static func main() -> Never {
        let arguments = CommandLine.arguments
        if (arguments[0] as NSString).lastPathComponent == Askpass.name { exit(Askpass.run(Array(arguments.dropFirst()))) }
        let first = arguments.count > 1 ? arguments[1] : nil
        if let first, !first.hasPrefix("-") {
            exit(RemoteControl.run(Array(arguments.dropFirst())))
        }
        if first == "-h" || first == "--help" {
            print(RemoteControl.help, terminator: "")
            exit(0)
        }
        if first == "-v" || first == "--version" {
            print(String(cString: upaa_version()))
            exit(0)
        }

        let defaults = Config()
        do {
            if let path = value(after: "--snapshot", in: arguments) {
                try Snapshot.write(
                    to: URL(fileURLWithPath: path), cols: defaults.cols, rows: defaults.rows,
                    command: value(after: "--command", in: arguments), input: value(after: "--input", in: arguments))
                exit(0)
            }

            if let index = arguments.firstIndex(of: "--compare-png"), index + 2 < arguments.count {
                let difference = try Snapshot.difference(
                    URL(fileURLWithPath: arguments[index + 1]), URL(fileURLWithPath: arguments[index + 2]))
                print(String(format: "Differing pixels: %.4f%%", difference * 100))
                exit(difference == 0 ? 0 : 1)
            }

            if let file = value(after: "--bench-headless", in: arguments) {
                let result = try Snapshot.bench(file: file, cols: defaults.cols, rows: defaults.rows)
                let maxFrame = value(after: "--max-frame-ms", in: arguments).flatMap(Double.init) ?? .infinity
                let minSpeed = value(after: "--min-mb-per-s", in: arguments).flatMap(Double.init) ?? 0
                print(String(format: "cat (no rendering): %.1f MB/s (min %.1f)", result.megabytesPerSecond, minSpeed))
                print(String(format: "1 frame build: %.3f ms (max %.1f)", result.frameMilliseconds, maxFrame))
                exit(result.megabytesPerSecond >= minSpeed && result.frameMilliseconds <= maxFrame ? 0 : 1)
            }
        } catch {
            RemoteControl.printError("upaa: \(error)\n")
            exit(1)
        }
        // Anything else on the command line is a mistake, such as a mistyped option, so the app does not start for it.
        if first != nil, !onlyDefaults(arguments.dropFirst().filter { !$0.hasPrefix(processSerialNumber) }) {
            RemoteControl.printError(RemoteControl.help)
            exit(Int32(RemoteControl.usageCode))
        }

        OldIdentifier.copy(from: OldIdentifier.identifier, to: Bundle.main.bundleIdentifier,
                           library: FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0])
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.mainMenu = makeMainMenu(recentTabs: delegate.closedTabs)
        app.delegate = delegate
        app.run()
        exit(0)
    }

    /// Whether the arguments are only pairs such as -AppleLanguages '(ja)', which set a default for this run
    /// (UserDefaults' argument domain).
    private static func onlyDefaults(_ arguments: [String]) -> Bool {
        arguments.count.isMultiple(of: 2) && stride(from: 0, to: arguments.count, by: 2).allSatisfy {
            arguments[$0].count > 1 && arguments[$0].hasPrefix("-") && !arguments[$0].hasPrefix("--")
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Kept here, since a menu does not keep its delegate.
    private static let claudeFolders = ClaudeFolders()

    /// The main menu's items for upaa's commands, by the command's name in a keybind line (Action in
    /// core/src/config/Action.zig), and the hidden copies of them that bindKeys made for their other keys.
    static var commands: [String: NSMenuItem] = [:]
    private static var keyCopies: [NSMenuItem] = []
    /// Cmd-1 to Cmd-8 pick a tab, and Cmd-9 the last one, as in Ghostty.
    private static let tabNumbers = 1...9

    /// Adds an item for the command named as in a keybind line; bindKeys gives it its keys.
    @discardableResult
    private static func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ command: String) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        // AppKit gives Minimize Cmd-M by itself until the item has had another key, so a config could not take it off (#454).
        item.keyEquivalent = " "
        item.keyEquivalent = ""
        commands[command] = item
        return item
    }

    /// File > New Claude Tab In, which has no command of its own.
    private static var claudeIn: NSMenuItem?
    /// The commands for Claude Code, hidden with claude = false.
    static let claudeCommands = ["new_claude_tab", "open_past_claude_session", "next_waiting_tab", askAboutOutput]
    /// This one is in a pane's menu too (TerminalView.menu).
    static let askAboutOutput = "ask_claude_about_output"

    /// Edit > Undo, Redo and Cut (#629), with the keys they have in every Mac app. They are for text fields only: AppKit
    /// turns them off while a pane has the keyboard. So they have no command, and a keybind line for one of the keys has it.
    private static var fieldItems: [(item: NSMenuItem, key: String)] = []

    /// Gives upaa's commands in the main menu the keys the config binds them to (Config.keybinds): a command's first key
    /// is on its item, and each other key on a hidden copy after it. The Claude Code items are hidden with claude =
    /// false, and get no keys. Called again when the config changes.
    static func bindKeys(_ config: Config) {
        for copy in keyCopies { copy.menu?.removeItem(copy) }
        keyCopies = []
        for item in commands.values { item.keyEquivalent = "" }
        for (item, key) in fieldItems { item.keyEquivalent = key }
        for item in claudeCommands.compactMap({ commands[$0] }) + [claudeIn].compactMap({ $0 }) { item.isHidden = !config.claude }
        for bind in config.keybinds {
            guard var item = commands[bind.action], config.claude || !claudeCommands.contains(bind.action) else { continue }
            if bind.modifiers == .command { fieldItems.first { $0.key == bind.key }?.item.keyEquivalent = "" }
            if !item.keyEquivalent.isEmpty, let menu = item.menu {
                let copy = NSMenuItem(title: item.title, action: item.action, keyEquivalent: "")
                copy.target = item.target
                copy.tag = item.tag
                copy.isHidden = true
                copy.allowsKeyEquivalentWhenHidden = true
                menu.insertItem(copy, at: menu.index(of: item) + 1)
                keyCopies.append(copy)
                item = copy
            }
            item.keyEquivalent = bind.key
            item.keyEquivalentModifierMask = bind.modifiers
        }
    }

    /// recentTabs fills File > Recent Tabs as it opens. The keys of upaa's commands are set by bindKeys.
    static func makeMainMenu(recentTabs: NSMenuDelegate) -> NSMenu {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        // The items every Mac app has, in their usual order.
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "About upaa"), action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: String(localized: "Update and Restart…"), action: #selector(AppDelegate.installUpdate(_:)),
                        keyEquivalent: "")
        appMenu.addItem(withTitle: String(localized: "Licenses"), action: #selector(AppDelegate.showLicenses(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        add(appMenu, String(localized: "Settings…"), #selector(AppDelegate.showSettings(_:)), "open_config")
        add(appMenu, String(localized: "Secure Keyboard Entry"), #selector(SecureInput.toggle(_:)), "toggle_secure_input")
            .target = SecureInput.shared
        appMenu.addItem(.separator())
        let services = NSMenu(title: String(localized: "Services"))
        appMenu.addItem(withTitle: String(localized: "Services"), action: nil, keyEquivalent: "").submenu = services
        NSApplication.shared.servicesMenu = services
        appMenu.addItem(.separator())
        add(appMenu, String(localized: "Hide upaa"), #selector(NSApplication.hide(_:)), "hide")
        add(appMenu, String(localized: "Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "hide_others")
        appMenu.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        add(appMenu, String(localized: "Quit upaa"), #selector(NSApplication.terminate(_:)), "quit")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // New Window goes to AppDelegate; the tab and pane items go to the key window's TabbedWindow (its delegate).
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: String(localized: "File"))
        fileItem.submenu = fileMenu
        add(fileMenu, String(localized: "New Window"), #selector(AppDelegate.newWindow(_:)), "new_window")
        add(fileMenu, String(localized: "New Tab"), #selector(TabbedWindow.newTab(_:)), "new_tab")
        add(fileMenu, String(localized: "New Claude Tab"), #selector(TabbedWindow.newClaudeTab(_:)), "new_claude_tab")
        let claudeMenu = NSMenu(title: String(localized: "New Claude Tab In"))
        claudeMenu.delegate = claudeFolders
        claudeIn = fileMenu.addItem(withTitle: String(localized: "New Claude Tab In"), action: nil, keyEquivalent: "")
        claudeIn?.submenu = claudeMenu
        add(fileMenu, String(localized: "Reopen Closed Tab"), #selector(TabbedWindow.reopenClosedTab(_:)), "reopen_closed_tab")
        // Its command has the name from when it opened only the tabs with Claude Code, which configs use.
        add(fileMenu, String(localized: "Reopen Tabs from Last Time"), #selector(AppDelegate.reopenLastTabs(_:)),
            "reopen_claude_sessions")
        add(fileMenu, String(localized: "Open Past Claude Session…"), #selector(AppDelegate.showPastClaudeSessions(_:)),
            "open_past_claude_session")
        let recentMenu = NSMenu(title: String(localized: "Recent Tabs"))
        recentMenu.delegate = recentTabs
        fileMenu.addItem(withTitle: String(localized: "Recent Tabs"), action: nil, keyEquivalent: "").submenu = recentMenu
        add(fileMenu, String(localized: "Choose from Recent Tabs…"), #selector(AppDelegate.chooseRecentTabs(_:)),
            "choose_recent_tabs")
        add(fileMenu, String(localized: "Split Right"), #selector(TabbedWindow.splitRight(_:)), "new_split:right")
        add(fileMenu, String(localized: "Split Down"), #selector(TabbedWindow.splitDown(_:)), "new_split:down")
        add(fileMenu, String(localized: "Close"), #selector(TabbedWindow.closePane(_:)), "close_surface")
        add(fileMenu, String(localized: "Close Tab"), #selector(TabbedWindow.closeTab(_:)), "close_tab")
        // The window's close button, which asks first while a program runs and keeps the tabs for Cmd-Shift-T.
        add(fileMenu, String(localized: "Close Window"), #selector(NSWindow.performClose(_:)), "close_window")
        mainMenu.addItem(fileItem)

        // The actions go to the first responder (TerminalView, or a text field).
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: String(localized: "Edit"))
        editItem.submenu = editMenu
        // A capital letter is the key with Shift.
        fieldItems = [
            (editMenu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: ""), "z"),
            (editMenu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: ""), "Z"),
        ]
        editMenu.addItem(.separator())
        fieldItems.append((editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: ""), "x"))
        add(editMenu, String(localized: "Copy"), #selector(TerminalView.copy(_:)), "copy_to_clipboard")
        add(editMenu, String(localized: "Paste"), #selector(TerminalView.paste(_:)), "paste_from_clipboard")
        add(editMenu, String(localized: "Paste Selection"), #selector(TerminalView.pasteSelection(_:)), "paste_from_selection")
        add(editMenu, String(localized: "Ask Claude About Last Output"), #selector(TabbedWindow.askClaudeAboutOutput(_:)),
            askAboutOutput)
        add(editMenu, String(localized: "Select All"), #selector(NSResponder.selectAll(_:)), "select_all")
        add(editMenu, String(localized: "Clear Screen"), #selector(TerminalView.clearScreen(_:)), "clear_screen")
        editMenu.addItem(.separator())
        let findMenu = NSMenu(title: String(localized: "Find"))
        add(findMenu, String(localized: "Find…"), #selector(TerminalView.showFindBar(_:)), "start_search")
        add(findMenu, String(localized: "Find Next"), #selector(TerminalView.findNextMatch(_:)), "navigate_search:next")
        add(findMenu, String(localized: "Find Previous"), #selector(TerminalView.findPreviousMatch(_:)), "navigate_search:previous")
        add(findMenu, String(localized: "Use Selection for Find"), #selector(TerminalView.useSelectionForFind(_:)), "search_selection")
        editMenu.addItem(withTitle: String(localized: "Find"), action: nil, keyEquivalent: "").submenu = findMenu
        mainMenu.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: String(localized: "View"))
        viewItem.submenu = viewMenu
        // AppKit names the item Show or Hide Sidebar as the tab list is hidden or shown.
        add(viewMenu, String(localized: "Show Sidebar"), #selector(NSSplitViewController.toggleSidebar(_:)), "toggle_tab_bar")
        add(viewMenu, String(localized: "Changes Panel"), #selector(TabbedWindow.toggleSidePanel(_:)), "toggle_changes_panel")
        add(viewMenu, String(localized: "Links Panel"), #selector(TabbedWindow.toggleLinksPanel(_:)), "toggle_links_panel")
        add(viewMenu, String(localized: "Usage"), #selector(TabbedWindow.toggleUsagePanel(_:)), "toggle_usage_panel")
        viewMenu.addItem(.separator())
        // The scrollback.
        add(viewMenu, String(localized: "Previous Prompt"), #selector(TerminalView.scrollToPreviousPrompt(_:)), "jump_to_prompt:-1")
        add(viewMenu, String(localized: "Next Prompt"), #selector(TerminalView.scrollToNextPrompt(_:)), "jump_to_prompt:1")
        add(viewMenu, String(localized: "Page Up"), #selector(NSResponder.scrollPageUp(_:)), "scroll_page_up")
        add(viewMenu, String(localized: "Page Down"), #selector(NSResponder.scrollPageDown(_:)), "scroll_page_down")
        add(viewMenu, String(localized: "Scroll to Top"), #selector(NSResponder.scrollToBeginningOfDocument(_:)), "scroll_to_top")
        add(viewMenu, String(localized: "Scroll to Bottom"), #selector(NSResponder.scrollToEndOfDocument(_:)), "scroll_to_bottom")
        viewMenu.addItem(.separator())
        add(viewMenu, String(localized: "Default Font Size"), #selector(AppDelegate.defaultFontSize(_:)), "reset_font_size")
        add(viewMenu, String(localized: "Bigger"), #selector(AppDelegate.biggerFont(_:)), "increase_font_size:1")
        add(viewMenu, String(localized: "Smaller"), #selector(AppDelegate.smallerFont(_:)), "decrease_font_size:1")
        viewMenu.addItem(.separator())
        // Control-Cmd-F, as in other macOS apps, and Cmd-Return as in Ghostty (#276).
        add(viewMenu, String(localized: "Enter Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "toggle_fullscreen")
        mainMenu.addItem(viewItem)

        // upaa draws its own tabs, so AppKit's window tabs (and the menu items it adds for them) are turned off.
        NSWindow.allowsAutomaticWindowTabbing = false
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: String(localized: "Window"))
        add(windowMenu, String(localized: "Minimize"), #selector(NSWindow.performMiniaturize(_:)), "minimize")
        add(windowMenu, String(localized: "Show Previous Pane"), #selector(TabbedWindow.showPreviousPane(_:)), "goto_split:previous")
        add(windowMenu, String(localized: "Show Next Pane"), #selector(TabbedWindow.showNextPane(_:)), "goto_split:next")
        // The edge, in window coordinates where up is maxY, is the item's tag: the one to move past for Show Pane, and
        // the one to move the divider toward for Move Divider. The name is the direction's in a keybind line.
        let directions: [(edge: NSRectEdge, name: String, show: String, move: String)] = [
            (.maxY, "up", String(localized: "Show Pane Above"), String(localized: "Move Divider Up")),
            (.minY, "down", String(localized: "Show Pane Below"), String(localized: "Move Divider Down")),
            (.minX, "left", String(localized: "Show Pane Left"), String(localized: "Move Divider Left")),
            (.maxX, "right", String(localized: "Show Pane Right"), String(localized: "Move Divider Right")),
        ]
        for direction in directions {
            add(windowMenu, direction.show, #selector(TabbedWindow.showPane(_:)), "goto_split:\(direction.name)").tag = Int(direction.edge.rawValue)
        }
        add(windowMenu, String(localized: "Zoom Pane"), #selector(TabbedWindow.toggleZoom(_:)), "toggle_split_zoom")
        let resizeMenu = NSMenu(title: String(localized: "Resize Pane"))
        add(resizeMenu, String(localized: "Make Panes Equal"), #selector(TabbedWindow.equalizePanes(_:)), "equalize_splits")
        for direction in directions {
            // Ghostty's name, with its amount; the divider moves by TabbedWindow's own step.
            add(resizeMenu, direction.move, #selector(TabbedWindow.resizePane(_:)), "resize_split:\(direction.name),10")
                .tag = Int(direction.edge.rawValue)
        }
        windowMenu.addItem(withTitle: String(localized: "Resize Pane"), action: nil, keyEquivalent: "").submenu = resizeMenu
        add(windowMenu, String(localized: "Show Previous Tab"), #selector(TabbedWindow.showPreviousTab(_:)), "previous_tab")
        add(windowMenu, String(localized: "Show Next Tab"), #selector(TabbedWindow.showNextTab(_:)), "next_tab")
        add(windowMenu, String(localized: "Show Next Waiting Tab"), #selector(AppDelegate.showNextWaitingTab(_:)), "next_waiting_tab")
        // The tabs by number, without listing nine items in the menu.
        for number in tabNumbers {
            let command = number == tabNumbers.upperBound ? "last_tab" : "goto_tab:\(number)"
            let item = add(windowMenu, "Show Tab \(number)", #selector(TabbedWindow.showTab(_:)), command)
            item.tag = number
            item.isHidden = true
            item.allowsKeyEquivalentWhenHidden = true
        }
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApplication.shared.windowsMenu = windowMenu
        return mainMenu
    }
}
