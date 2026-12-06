import AppKit
import CUpaaCore

/// Entry point of the app. The executable (Sources/upaa/main.swift) calls only this.
///
/// Arguments:
///   list, focus, new-tab, split, read, close, send ...
///                                        From a pane, act on the app's tabs and panes (RemoteControl)
///   -h, --help                           Print how to use the upaa command and exit
///   -v, --version                        Print the version and exit
///   --snapshot <png> [--command <command>] [--input <string>]
///                                        Send a string to the shell (or to --command if given), write the resulting screen to a PNG, and exit
///   --compare-png <baseline> <current> [--max-diff <ratio>]
///                                        Compare two PNGs. Fail if the ratio of differing pixels exceeds the limit (default 0.01)
///   --bench-headless <file> [--max-frame-ms <ms>] [--min-mb-per-s <MB/s>]
///                                        Without a window, measure how fast the file is cat'ed and how long one frame takes to build. Fail if outside the upper or lower limit
public enum UpaaApp {
    /// The start of the argument that older macOS adds when Finder or the Dock opens an app (-psn_0_12345).
    private static let processSerialNumber = "-psn_"
    /// --compare-png's limit without --max-diff.
    private static let defaultMaxDiff = 0.01

    public static func main() -> Never {
        let arguments = CommandLine.arguments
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
                let limit = value(after: "--max-diff", in: arguments).flatMap(Double.init) ?? defaultMaxDiff
                print(String(format: "Differing pixels: %.4f%% (limit %.4f%%)", difference * 100, limit * 100))
                exit(difference <= limit ? 0 : 1)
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
            FileHandle.standardError.write(Data("upaa: \(error)\n".utf8))
            exit(1)
        }
        // Anything else on the command line is a mistake, such as a mistyped option, so the app does not start for it.
        if first != nil, !onlyDefaults(arguments.dropFirst().filter { !$0.hasPrefix(processSerialNumber) }) {
            FileHandle.standardError.write(Data(RemoteControl.help.utf8))
            exit(Int32(RemoteControl.usageCode))
        }

        OldIdentifier.copy()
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

    /// A menu item's key equivalent for a key with no character, such as an arrow (NSUpArrowFunctionKey).
    private static func functionKey(_ key: Int) -> String {
        String(Character(UnicodeScalar(UInt32(key))!))
    }

    /// recentTabs fills File > Recent Tabs as it opens.
    private static func makeMainMenu(recentTabs: NSMenuDelegate) -> NSMenu {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        // The items every Mac app has, in their usual order.
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "About upaa"), action: #selector(AppDelegate.showAbout(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: String(localized: "Licenses"), action: #selector(AppDelegate.showLicenses(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(withTitle: String(localized: "Secure Keyboard Entry"), action: #selector(SecureInput.toggle(_:)), keyEquivalent: "")
            .target = SecureInput.shared
        appMenu.addItem(.separator())
        let services = NSMenu(title: String(localized: "Services"))
        appMenu.addItem(withTitle: String(localized: "Services"), action: nil, keyEquivalent: "").submenu = services
        NSApplication.shared.servicesMenu = services
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Hide upaa"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: String(localized: "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: String(localized: "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Quit upaa"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // New Window goes to AppDelegate; the tab and pane items go to the key window's TabbedWindow (its delegate).
        // The keys for upaa's own commands are all set here.
        let fileItem = NSMenuItem()
        fileItem.submenu = NSMenu(title: String(localized: "File"))
        fileItem.submenu?.addItem(withTitle: String(localized: "New Window"), action: #selector(AppDelegate.newWindow(_:)), keyEquivalent: "n")
        fileItem.submenu?.addItem(withTitle: String(localized: "New Tab"), action: #selector(TabbedWindow.newTab(_:)), keyEquivalent: "t")
        fileItem.submenu?.addItem(withTitle: String(localized: "New Claude Tab"), action: #selector(TabbedWindow.newClaudeTab(_:)), keyEquivalent: "")
        let claudeMenu = NSMenu(title: String(localized: "New Claude Tab In"))
        claudeMenu.delegate = claudeFolders
        fileItem.submenu?.addItem(withTitle: String(localized: "New Claude Tab In"), action: nil, keyEquivalent: "").submenu = claudeMenu
        fileItem.submenu?.addItem(withTitle: String(localized: "Reopen Closed Tab"), action: #selector(TabbedWindow.reopenClosedTab(_:)), keyEquivalent: "T")
        fileItem.submenu?.addItem(withTitle: String(localized: "Reopen Claude Sessions from Last Time"),
                                  action: #selector(AppDelegate.reopenLastClaudeSessions(_:)), keyEquivalent: "")
        fileItem.submenu?.addItem(withTitle: String(localized: "Open Past Claude Session…"),
                                  action: #selector(AppDelegate.showPastClaudeSessions(_:)), keyEquivalent: "")
        let recentMenu = NSMenu(title: String(localized: "Recent Tabs"))
        recentMenu.delegate = recentTabs
        fileItem.submenu?.addItem(withTitle: String(localized: "Recent Tabs"), action: nil, keyEquivalent: "").submenu = recentMenu
        fileItem.submenu?.addItem(withTitle: String(localized: "Split Right"), action: #selector(TabbedWindow.splitRight(_:)), keyEquivalent: "d")
        fileItem.submenu?.addItem(withTitle: String(localized: "Split Down"), action: #selector(TabbedWindow.splitDown(_:)), keyEquivalent: "D")
        fileItem.submenu?.addItem(withTitle: String(localized: "Close"), action: #selector(TabbedWindow.closePane(_:)), keyEquivalent: "w")
        fileItem.submenu?.addItem(withTitle: String(localized: "Close Tab"), action: #selector(TabbedWindow.closeTab(_:)), keyEquivalent: "w")
            .keyEquivalentModifierMask = [.command, .option]
        // The window's close button, which asks first while a program runs and keeps the tabs for Cmd-Shift-T.
        fileItem.submenu?.addItem(withTitle: String(localized: "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "W")
        mainMenu.addItem(fileItem)

        // The actions go to the first responder (TerminalView).
        let editItem = NSMenuItem()
        editItem.submenu = NSMenu(title: String(localized: "Edit"))
        editItem.submenu?.addItem(withTitle: String(localized: "Copy"), action: #selector(TerminalView.copy(_:)), keyEquivalent: "c")
        editItem.submenu?.addItem(withTitle: String(localized: "Paste"), action: #selector(TerminalView.paste(_:)), keyEquivalent: "v")
        editItem.submenu?.addItem(withTitle: String(localized: "Paste Selection"), action: #selector(TerminalView.pasteSelection(_:)),
                                  keyEquivalent: "V")
        editItem.submenu?.addItem(withTitle: String(localized: "Select All"), action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu?.addItem(withTitle: String(localized: "Clear Screen"), action: #selector(TerminalView.clearScreen(_:)), keyEquivalent: "k")
        editItem.submenu?.addItem(.separator())
        let findMenu = NSMenu(title: String(localized: "Find"))
        findMenu.addItem(withTitle: String(localized: "Find…"), action: #selector(TerminalView.showFindBar(_:)), keyEquivalent: "f")
        findMenu.addItem(withTitle: String(localized: "Find Next"), action: #selector(TerminalView.findNextMatch(_:)), keyEquivalent: "g")
        findMenu.addItem(withTitle: String(localized: "Find Previous"), action: #selector(TerminalView.findPreviousMatch(_:)), keyEquivalent: "G")
        editItem.submenu?.addItem(withTitle: String(localized: "Find"), action: nil, keyEquivalent: "").submenu = findMenu
        mainMenu.addItem(editItem)

        let viewItem = NSMenuItem()
        viewItem.submenu = NSMenu(title: String(localized: "View"))
        // AppKit names the item Show or Hide Sidebar as the tab list is hidden or shown.
        viewItem.submenu?.addItem(withTitle: String(localized: "Show Sidebar"), action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "b")
        viewItem.submenu?.addItem(withTitle: String(localized: "Changes Panel"), action: #selector(TabbedWindow.toggleSidePanel(_:)), keyEquivalent: "j")
        viewItem.submenu?.addItem(withTitle: String(localized: "Links Panel"), action: #selector(TabbedWindow.toggleLinksPanel(_:)), keyEquivalent: "J")
        viewItem.submenu?.addItem(withTitle: String(localized: "Usage"), action: #selector(TabbedWindow.toggleUsagePanel(_:)), keyEquivalent: "j")
            .keyEquivalentModifierMask = [.command, .option]
        viewItem.submenu?.addItem(.separator())
        // The scrollback, with the keys Ghostty gives these on macOS.
        viewItem.submenu?.addItem(withTitle: String(localized: "Previous Prompt"), action: #selector(TerminalView.scrollToPreviousPrompt(_:)),
                                  keyEquivalent: functionKey(NSUpArrowFunctionKey))
        viewItem.submenu?.addItem(withTitle: String(localized: "Next Prompt"), action: #selector(TerminalView.scrollToNextPrompt(_:)),
                                  keyEquivalent: functionKey(NSDownArrowFunctionKey))
        // Cmd-Shift-Up and Cmd-Shift-Down as well, as in Ghostty.
        let prompts = [(String(localized: "Previous Prompt"), #selector(TerminalView.scrollToPreviousPrompt(_:)), NSUpArrowFunctionKey),
                       (String(localized: "Next Prompt"), #selector(TerminalView.scrollToNextPrompt(_:)), NSDownArrowFunctionKey)]
        for (title, action, key) in prompts {
            let item = viewItem.submenu!.addItem(withTitle: title, action: action, keyEquivalent: functionKey(key))
            item.keyEquivalentModifierMask = [.command, .shift]
            item.isHidden = true
            item.allowsKeyEquivalentWhenHidden = true
        }
        viewItem.submenu?.addItem(withTitle: String(localized: "Page Up"), action: #selector(NSResponder.scrollPageUp(_:)),
                                  keyEquivalent: functionKey(NSPageUpFunctionKey))
        viewItem.submenu?.addItem(withTitle: String(localized: "Page Down"), action: #selector(NSResponder.scrollPageDown(_:)),
                                  keyEquivalent: functionKey(NSPageDownFunctionKey))
        viewItem.submenu?.addItem(withTitle: String(localized: "Scroll to Top"), action: #selector(NSResponder.scrollToBeginningOfDocument(_:)),
                                  keyEquivalent: functionKey(NSHomeFunctionKey))
        viewItem.submenu?.addItem(withTitle: String(localized: "Scroll to Bottom"), action: #selector(NSResponder.scrollToEndOfDocument(_:)),
                                  keyEquivalent: functionKey(NSEndFunctionKey))
        viewItem.submenu?.addItem(.separator())
        viewItem.submenu?.addItem(withTitle: String(localized: "Default Font Size"), action: #selector(AppDelegate.defaultFontSize(_:)), keyEquivalent: "0")
        viewItem.submenu?.addItem(withTitle: String(localized: "Bigger"), action: #selector(AppDelegate.biggerFont(_:)), keyEquivalent: "+")
        // Cmd-= as well, since + needs Shift on a US keyboard.
        let bigger = viewItem.submenu!.addItem(withTitle: String(localized: "Bigger"), action: #selector(AppDelegate.biggerFont(_:)), keyEquivalent: "=")
        bigger.isHidden = true
        bigger.allowsKeyEquivalentWhenHidden = true
        viewItem.submenu?.addItem(withTitle: String(localized: "Smaller"), action: #selector(AppDelegate.smallerFont(_:)), keyEquivalent: "-")
        // Cmd-Return, as in Ghostty, besides Control-Cmd-F on the item that AppKit adds to this menu itself (#276).
        let fullScreen = viewItem.submenu!.addItem(withTitle: String(localized: "Toggle Full Screen"),
                                                   action: #selector(TabbedWindow.fullScreen(_:)), keyEquivalent: "\r")
        fullScreen.isHidden = true
        fullScreen.allowsKeyEquivalentWhenHidden = true
        mainMenu.addItem(viewItem)

        // upaa draws its own tabs, so AppKit's window tabs (and the menu items it adds for them) are turned off.
        NSWindow.allowsAutomaticWindowTabbing = false
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: String(localized: "Show Previous Pane"), action: #selector(TabbedWindow.showPreviousPane(_:)), keyEquivalent: "[")
        windowMenu.addItem(withTitle: String(localized: "Show Next Pane"), action: #selector(TabbedWindow.showNextPane(_:)), keyEquivalent: "]")
        // The edge, in window coordinates where up is maxY, is the item's tag: the one to move past for Show Pane, and
        // the one to move the divider toward for Move Divider.
        let directions: [(edge: NSRectEdge, key: Int, show: String, move: String)] = [
            (.maxY, NSUpArrowFunctionKey, String(localized: "Show Pane Above"), String(localized: "Move Divider Up")),
            (.minY, NSDownArrowFunctionKey, String(localized: "Show Pane Below"), String(localized: "Move Divider Down")),
            (.minX, NSLeftArrowFunctionKey, String(localized: "Show Pane Left"), String(localized: "Move Divider Left")),
            (.maxX, NSRightArrowFunctionKey, String(localized: "Show Pane Right"), String(localized: "Move Divider Right")),
        ]
        for direction in directions {
            let item = windowMenu.addItem(withTitle: direction.show, action: #selector(TabbedWindow.showPane(_:)),
                                          keyEquivalent: functionKey(direction.key))
            item.keyEquivalentModifierMask = [.command, .option]
            item.tag = Int(direction.edge.rawValue)
        }
        windowMenu.addItem(withTitle: String(localized: "Zoom Pane"), action: #selector(TabbedWindow.toggleZoom(_:)), keyEquivalent: "\r")
            .keyEquivalentModifierMask = [.command, .shift]
        // The keys Ghostty gives resizing splits.
        let resizeMenu = NSMenu(title: String(localized: "Resize Pane"))
        resizeMenu.addItem(withTitle: String(localized: "Make Panes Equal"), action: #selector(TabbedWindow.equalizePanes(_:)), keyEquivalent: "=")
            .keyEquivalentModifierMask = [.command, .control]
        for direction in directions {
            let item = resizeMenu.addItem(withTitle: direction.move, action: #selector(TabbedWindow.resizePane(_:)),
                                          keyEquivalent: functionKey(direction.key))
            item.keyEquivalentModifierMask = [.command, .control]
            item.tag = Int(direction.edge.rawValue)
        }
        windowMenu.addItem(withTitle: String(localized: "Resize Pane"), action: nil, keyEquivalent: "").submenu = resizeMenu
        windowMenu.addItem(withTitle: String(localized: "Show Previous Tab"), action: #selector(TabbedWindow.showPreviousTab(_:)), keyEquivalent: "{")
        windowMenu.addItem(withTitle: String(localized: "Show Next Tab"), action: #selector(TabbedWindow.showNextTab(_:)), keyEquivalent: "}")
        // Cmd-1 to Cmd-9 pick a tab without listing nine items in the menu.
        for number in 1...9 {
            let item = windowMenu.addItem(withTitle: "Show Tab \(number)", action: #selector(TabbedWindow.showTab(_:)), keyEquivalent: "\(number)")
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
