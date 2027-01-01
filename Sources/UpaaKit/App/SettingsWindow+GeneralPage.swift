import AppKit

/// Settings > General.
extension SettingsWindow {
    /// The appearance control's segments, in order: the Mac's mode (nil), then light and dark.
    private static let appearanceChoices: [NSAppearance.Name?] = [nil, .aqua, .darkAqua]
    /// The languages the menu offers after the Mac's, by code.
    private static let languageChoices = Config.languages.values.sorted()
    /// The days the retention menu offers; 0 keeps closed tabs until upaa quits. Another value in the file is added.
    private static let retentionChoices = [0, 1, 7, 30]

    func makeGeneral() -> NSView {
        languageButton.addItem(withTitle: String(localized: "Same as System"))
        languageButton.lastItem?.representedObject = ""
        // Each language named in itself (English, 日本語), as macOS's language menus do.
        for code in Self.languageChoices {
            languageButton.addItem(withTitle: Locale(identifier: code).localizedString(forLanguageCode: code) ?? code)
            languageButton.lastItem?.representedObject = code
        }
        languageButton.target = self
        languageButton.action = #selector(languageChanged(_:))
        appearanceControl.target = self
        appearanceControl.action = #selector(appearanceChanged(_:))
        mascotSwitch.target = self
        mascotSwitch.action = #selector(mascotChanged(_:))
        chimeSwitch.target = self
        chimeSwitch.action = #selector(chimeChanged(_:))
        updateSwitch.target = self
        updateSwitch.action = #selector(updateChanged(_:))
        commandFinishSwitch.target = self
        commandFinishSwitch.action = #selector(commandFinishChanged(_:))
        for (_, _, control) in featureSwitches {
            control.target = self
            control.action = #selector(featureChanged(_:))
        }
        retentionButton.target = self
        retentionButton.action = #selector(retentionChanged(_:))
        editorButton.target = self
        editorButton.action = #selector(editorChanged(_:))
        return makePage(.general, [
            Self.group(String(localized: "Display"), [
                Self.row(String(localized: "Language"), detail: String(localized: "Changes when upaa is opened again."),
                         [languageButton]),
                Self.row(String(localized: "Appearance"),
                         detail: String(localized: "When you choose the colors, terminal windows follow the background you chose."),
                         [appearanceControl]),
            ]),
            Self.group(String(localized: "Mascot"), [
                Self.row(String(localized: "Show the axolotl behind the text"),
                         detail: String(localized: "It stops while nothing happens."), [mascotSwitch]),
                Self.row(String(localized: "Tell the time on the hour"),
                         detailField: chimeDetail, [chimeSwitch]),
            ]),
            Self.group(String(localized: "Notifications"), [
                Self.row(String(localized: "Use macOS notifications"),
                         detail: String(localized: "While upaa is behind other apps. In upaa, the tab or the mascot shows a program's notification."),
                         [featureSwitch("notifications")]),
                Self.row(String(localized: "Show how a long command ended"),
                         detail: String(localized: "When a command that ran for more than \(Int(CommandEnd.long)) seconds ends in a tab you are not looking at, the tab list says whether it succeeded and how long it took. In zsh and fish, not over ssh."),
                         [commandFinishSwitch]),
            ]),
            Self.group(String(localized: "Passwords"), [
                Self.row(String(localized: "Secure Keyboard Entry for passwords"),
                         detail: String(localized: "On while a program asks for one. Other apps cannot read the keys then, so text expanders do not work, and input switches to plain letters."),
                         [featureSwitch("macos-auto-secure-input")]),
            ]),
            Self.group(String(localized: "ssh"), [
                Self.row(String(localized: "Tell of old ssh keys"),
                         detail: String(localized: "A line under the ssh command, once a day for each destination, when the keys it can log in with are ed25519 or P-256. In zsh and fish."),
                         [featureSwitch("ssh-key-warning")]),
            ]),
            Self.group(String(localized: "Panels"), zip([String(localized: "Changes"), String(localized: "Links"), String(localized: "Usage")],
                                                         featureSwitches).map { Self.row($0, [$1.control]) },
                       note: String(localized: "A panel turned off is taken out of the window, with its button, its menu item and its shortcut.")),
            Self.group(String(localized: "Claude Code"), [
                Self.row(String(localized: "Work with Claude Code"), [featureSwitch("claude")]),
                Self.row(String(localized: "Keep the Mac awake while Claude Code works"),
                         detail: String(localized: "The display still turns off. Closing the lid still puts the Mac to sleep."),
                         [featureSwitch("claude-keep-awake")]),
                Self.row(String(localized: "Show a button on the last command's output"),
                         detail: String(localized: "It puts the output into the input of a Claude Code beside the pane. Edit > Ask Claude About Last Output works without it too. In zsh and fish, not over ssh."),
                         [featureSwitch("claude-output-button")]),
            ], note: String(localized: """
                With “Work with Claude Code” off, the tabs do not show what Claude Code does or follow its folder, a closed \
                tab does not resume its session, the menus have no Claude items, Claude Code started in a pane does not \
                get the skill for the upaa command, and the Mac is not kept awake.
                """)),
            Self.group(String(localized: "Updates"), [
                Self.row(String(localized: "Check for a new version every hour"),
                         detail: String(localized: "When there is one, upaa tells you; it does not update by itself."), [updateSwitch]),
            ]),
            Self.group(String(localized: "Closed Tabs"), [
                Self.row(String(localized: "Keep closed tabs for"), [retentionButton]),
            ], note: String(localized: """
                File > Recent Tabs lists them, with those open when upaa quit, and opening one again shows its screen and \
                scrollback above a new shell. \
                The screens are saved in your Caches folder, readable only by you. Those of open tabs are saved too, every \
                30 seconds, in case upaa crashes. Until upaa Quits saves nothing.
                """)),
            Self.group(String(localized: "Changes"), [
                Self.row(String(localized: "Open files in"), [editorButton]),
            ], note: String(localized: """
                A click on a line of a diff, or a Cmd-click on a path with a line in a pane (main.swift:12), opens the \
                file at that line in Zed, Visual Studio Code, Cursor, Xcode and JetBrains IDEs. The default app opens \
                the file only.
                """)),
        ])
    }

    /// "7 days", in the user's language.
    private static let dayFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day]
        formatter.unitsStyle = .full
        return formatter
    }()

    /// The settings of this page, as the file has them.
    func showGeneral() {
        languageButton.selectItem(at: config.language.flatMap { Self.languageChoices.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        appearanceControl.selectedSegment = Self.appearanceChoices.firstIndex(of: config.appearance) ?? 0
        mascotSwitch.state = config.mascot ? .on : .off
        chimeSwitch.state = config.mascotChime ? .on : .off
        chimeSwitch.isEnabled = config.mascot
        chimeDetail.stringValue = config.claude
            ? String(localized: "In a bubble, with how many tabs Claude is waiting in.") : String(localized: "In a bubble.")
        updateSwitch.state = config.autoUpdate ? .on : .off
        commandFinishSwitch.state = config.notifyCommandFinish ? .on : .off
        for (_, setting, control) in featureSwitches { control.state = config[keyPath: setting] ? .on : .off }
        for key in ["claude-keep-awake", "claude-output-button"] { featureSwitch(key).isEnabled = config.claude }
        retentionButton.removeAllItems()
        for days in Set(Self.retentionChoices + [config.closedTabDays]).sorted() {
            retentionButton.addItem(withTitle: days == 0
                ? String(localized: "Until upaa Quits")
                : Self.dayFormatter.string(from: DateComponents(day: days)) ?? "\(days)")
            retentionButton.lastItem?.tag = days
        }
        retentionButton.selectItem(withTag: config.closedTabDays)
        editorButton.removeAllItems()
        let installed = Editor.installed
        var editors: [(id: String, name: String)] = [("", String(localized: "Default App"))] + installed
        // An app the file names that is not on this Mac shows as its bundle identifier.
        if !config.editor.isEmpty, !installed.contains(where: { $0.id == config.editor }) {
            editors.append((config.editor, config.editor))
        }
        for editor in editors {
            editorButton.addItem(withTitle: editor.name)
            editorButton.lastItem?.representedObject = editor.id
        }
        editorButton.selectItem(at: editors.firstIndex { $0.id == config.editor } ?? 0)
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        let code = sender.selectedItem?.representedObject as? String ?? ""
        save("language", code.isEmpty ? [] : [code], nil)
    }

    /// Light or dark is written to the file; the Mac's mode takes the line out.
    @objc private func appearanceChanged(_ sender: NSSegmentedControl) {
        let name = Self.appearanceChoices[sender.selectedSegment]
        save("appearance", name.map { [$0 == .darkAqua ? "dark" : "light"] } ?? [], nil)
    }

    @objc private func mascotChanged(_ sender: NSSwitch) {
        save("mascot", ["\(sender.state == .on)"], nil)
    }

    @objc private func chimeChanged(_ sender: NSSwitch) {
        save("mascot-chime", ["\(sender.state == .on)"], nil)
    }

    @objc private func featureChanged(_ sender: NSSwitch) {
        guard let key = featureSwitches.first(where: { $0.control === sender })?.key else { return }
        save(key, ["\(sender.state == .on)"], nil)
    }

    @objc private func updateChanged(_ sender: NSSwitch) {
        save("auto-update", [sender.state == .on ? "check" : "off"], nil)
    }

    @objc private func commandFinishChanged(_ sender: NSSwitch) {
        save("notify-on-command-finish", [sender.state == .on ? "unfocused" : "never"], nil)
    }

    @objc private func retentionChanged(_ sender: NSPopUpButton) {
        let days = sender.selectedTag()
        save("closed-tab-retention", [days == 0 ? "none" : "\(days)d"], nil)
    }

    @objc private func editorChanged(_ sender: NSPopUpButton) {
        let id = sender.selectedItem?.representedObject as? String ?? ""
        save("editor", id.isEmpty ? [] : [id], nil)
    }
}
