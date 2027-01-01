import AppKit
import CUpaaCore

/// Settings from $XDG_CONFIG_HOME/upaa/config (~/.config/upaa/config when the variable is unset). Zig parses the text.
final class Config {
    let handle: OpaquePointer
    /// The file's text, to tell whether it changed.
    let text: String
    /// The font, then its fallbacks, one per line.
    let fontFamily: String
    /// Points.
    let fontSize: Double
    /// How much the window's ground (the default background color and the gradient under it) covers what is behind
    /// the window (0 to 1).
    let backgroundOpacity: Double
    /// How much of the gradient shows through the default background color (0 to 1); 0 is the plain color.
    let backgroundGradient: Double
    /// The gradient shows only while what is behind the window does: a fully opaque ground is the plain color.
    var gradientShown: Bool { backgroundOpacity < 1 }
    /// Cells.
    let cols: Int
    let rows: Int
    /// Whether the axolotl is drawn behind the text.
    let mascot: Bool
    /// Whether the axolotl tells the time on the hour in a bubble, with the tabs where Claude waits (Chime).
    let mascotChime: Bool
    /// Whether a program's notification that arrives while upaa is behind other apps goes to macOS's (Notifications).
    let notifications: Bool
    /// Whether a tab not looked at says how a long command ended (notify-on-command-finish, CommandEnd).
    let notifyCommandFinish: Bool
    /// Whether Secure Keyboard Entry turns on by itself while a program asks for a password (SecureInput).
    let autoSecureInput: Bool
    /// Whether a line under an ssh command says that it is set up to log in with a key on a short curve (SSHKeyWarning).
    let sshKeyWarning: Bool
    /// The lines that could not be read, each with its key (empty when the line has none) and in the user's language.
    let problems: [(key: String, text: String)]
    /// Whether the app opens the socket that the upaa command reaches it through from a pane (RemoteControl).
    let remoteControl: Bool
    /// Whether claude started in a pane loads upaa's Claude Code plugin (AppDelegate.shareClaudePlugin).
    let claudePlugin: Bool
    /// Whether the windows have the right panel's changes and links, and the AI tools' usage, with their menu items,
    /// buttons and reads (TabbedWindow.applyPanels).
    let changesPanel: Bool
    let linksPanel: Bool
    let usagePanel: Bool
    /// Whether the tabs are grouped by the git repository they are in (TabGroups).
    let tabsByProject: Bool
    /// Whether upaa works with Claude Code: reads what it does in the panes (TabbedWindow.readClaude), has the Claude
    /// tabs and sessions in its menus (UpaaApp.bindKeys) and passes it the plugin (AppDelegate.shareClaudePlugin).
    let claude: Bool
    /// Whether the Mac is kept from sleeping by itself while Claude Code works in a pane (KeepAwake); only while claude
    /// is on.
    let claudeKeepAwake: Bool
    /// Whether the output of a pane's last command has a button that puts it into a Claude Code beside it (PaneOutput).
    let claudeOutputButton: Bool
    /// Whether the app checks every hour for a newer release (UpdateCheck).
    let autoUpdate: Bool
    /// Whether the file names a foreground or a background, instead of following light and dark mode.
    let customColors: Bool
    /// How many days a closed tab's screen is kept on disk for File > Recent Tabs; 0 keeps none on disk (ClosedTabs).
    let closedTabDays: Int
    /// The bundle identifier of the app the Changes panel opens files in; empty when none is chosen (DefaultOpening).
    let editor: String
    /// The language code the app's text is in (language), or nil to follow the Mac's. Applied when upaa opens
    /// (applyLanguage).
    let language: String?
    /// Light or dark mode for the app (appearance), or nil to follow the Mac's. A background the file names still sets
    /// the terminal windows' mode (backgroundIsDark).
    let appearance: NSAppearance.Name?
    /// The domains whose links open without asking, subdomains included (link-trusted-domain lines, LinkOpener).
    let trustedDomains: [String]
    /// Which Option keys type as Alt (macos-option-as-alt), as UPAA_OPTION_AS_ALT_*; optionIsAlt reads it.
    let optionAsAlt: Int
    /// The keys bound to upaa's commands (keybind lines over the defaults in core/src/config/Keybind.zig): the command's
    /// name, and the key as a menu item's key equivalent. A command's first key is the one its menu item shows
    /// (UpaaApp.bindKeys).
    let keybinds: [(action: String, key: String, modifiers: NSEvent.ModifierFlags)]

    /// With no text, every setting is the default. Snapshots use this, so the baseline images do not depend on the user's file.
    init(text: String = "") {
        self.text = text
        let bytes = Array(text.utf8)
        handle = upaa_config_new(bytes, bytes.count)!
        let values = upaa_config_values(handle)
        fontFamily = String(cString: values.font_family)
        fontSize = values.font_size
        backgroundOpacity = values.background_opacity
        backgroundGradient = values.background_gradient
        cols = Int(values.window_width)
        rows = Int(values.window_height)
        mascot = values.mascot
        mascotChime = values.mascot_chime
        notifications = values.notifications
        notifyCommandFinish = values.notify_command_finish
        autoSecureInput = values.auto_secure_input
        sshKeyWarning = values.ssh_key_warning
        remoteControl = values.remote_control
        claudePlugin = values.claude_plugin
        changesPanel = values.changes_panel
        linksPanel = values.links_panel
        usagePanel = values.usage_panel
        tabsByProject = values.tabs_by_project
        claude = values.claude
        claudeKeepAwake = values.claude_keep_awake
        claudeOutputButton = values.claude_output_button
        autoUpdate = values.auto_update
        customColors = values.custom_colors
        closedTabDays = Int(values.closed_tab_days)
        editor = String(cString: values.editor)
        language = Self.languages[Int(values.language)]
        appearance = Self.appearances[Int(values.appearance)]
        trustedDomains = String(cString: values.link_trusted_domains).split(separator: "\n").map(String.init)
        optionAsAlt = Int(values.option_as_alt)
        keybinds = UnsafeBufferPointer(start: values.keybinds, count: values.keybind_count).map { bind in
            var modifiers = NSEvent.ModifierFlags()
            for (mod, flag) in Config.modifierFlags where Int(bind.mods) & mod != 0 { modifiers.insert(flag) }
            var key = UnicodeScalar(bind.key).map { String(Character($0)) } ?? ""
            // A menu item says Shift with a letter by the capital letter.
            if modifiers.contains(.shift), key.first?.isLetter == true {
                key = key.uppercased()
                modifiers.remove(.shift)
            }
            return (action: String(cString: bind.action), key: key, modifiers: modifiers)
        }
        problems = UnsafeBufferPointer(start: values.problems, count: values.problem_count).map { problem in
            let line = Int(problem.line)
            let start = Int(problem.key_start), end = start + Int(problem.key_len)
            let key = end <= bytes.count ? String(decoding: bytes[start..<end], as: UTF8.self) : ""
            switch Int(problem.kind) {
            case UPAA_CONFIG_UNKNOWN_KEY: return (key, String(localized: "config line \(line): unknown key \"\(key)\""))
            case UPAA_CONFIG_INVALID_VALUE: return (key, String(localized: "config line \(line): invalid value for \"\(key)\""))
            default: return (key, String(localized: "config line \(line): expected key = value"))
            }
        }
    }

    deinit {
        upaa_config_free(handle)
    }

    /// The font sizes the file takes; font_sizes in core/src/Config.zig is the same.
    static let fontSizes: ClosedRange<Double> = 4...200
    /// The cells window-width and window-height take; window_widths and window_heights in core/src/Config.zig are the same.
    static let windowWidths = 10...1000
    static let windowHeights = 4...1000

    /// language's values, by UPAA_LANGUAGE_*: the codes of the app's localizations.
    static let languages: [Int: String] = [Int(UPAA_LANGUAGE_EN): "en", Int(UPAA_LANGUAGE_JA): "ja"]
    /// appearance's values, by UPAA_APPEARANCE_*.
    static let appearances: [Int: NSAppearance.Name] = [Int(UPAA_APPEARANCE_LIGHT): .aqua, Int(UPAA_APPEARANCE_DARK): .darkAqua]

    /// Puts the file's language before the Mac's for this app, in its own defaults as macOS's per-app language does,
    /// so that the text is in it from now on. Called before any text is looked up. The app's own entry from before (a
    /// language chosen for upaa in System Settings, or none) is kept aside, and back on the Mac's language it returns.
    /// domain is the app's own in defaults, which also give what is set for every app.
    func applyLanguage(in defaults: UserDefaults, domain: String) {
        if let language {
            if defaults.object(forKey: Self.languagesBeforeKey) == nil {
                let own = defaults.persistentDomain(forName: domain)?[Self.languagesKey]
                defaults.set(own ?? [String](), forKey: Self.languagesBeforeKey)
            }
            defaults.set([language], forKey: Self.languagesKey)
        } else if let before = defaults.array(forKey: Self.languagesBeforeKey) {
            if before.isEmpty { defaults.removeObject(forKey: Self.languagesKey) } else { defaults.set(before, forKey: Self.languagesKey) }
            defaults.removeObject(forKey: Self.languagesBeforeKey)
        }
    }

    /// The defaults key macOS takes the app's languages from, and the one that keeps the app's own entry from before
    /// upaa wrote it (empty for none); present only while upaa's language is in place.
    private static let languagesKey = "AppleLanguages"
    private static let languagesBeforeKey = "UpaaLanguagesBefore"

    var fontFamilies: [String] { fontFamily.components(separatedBy: "\n") }

    /// The first key bound to the command, as a menu shows it (⇧⌘D), or nil when none is.
    func keys(for action: String) -> String? {
        guard let bind = keybinds.first(where: { $0.action == action }) else { return nil }
        let modifiers = bind.modifiers.union(bind.key.first?.isUppercase == true ? .shift : [])
        let code = bind.key.unicodeScalars.first.map { Int($0.value) } ?? 0
        let key = (NSF1FunctionKey...NSF35FunctionKey).contains(code) ? "F\(code - NSF1FunctionKey + 1)"
            : Self.keySymbols[bind.key] ?? bind.key.uppercased()
        return Self.modifierSymbols.filter { modifiers.contains($0.flag) }.map(\.symbol).joined() + key
    }

    /// A button's tip: the name, then the command's key when it has one, as in Split Right (⌘D).
    func tip(_ name: String, for action: String) -> String {
        keys(for: action).map { "\(name) (\($0))" } ?? name
    }

    /// The modifiers of a keybind (UPAA_MOD_*).
    private static let modifierFlags: [(Int, NSEvent.ModifierFlags)] = [
        (UPAA_MOD_SHIFT, .shift), (UPAA_MOD_CTRL, .control), (UPAA_MOD_ALT, .option), (UPAA_MOD_SUPER, .command),
    ]
    /// The modifiers' symbols, in the order a menu shows them.
    private static let modifierSymbols: [(flag: NSEvent.ModifierFlags, symbol: String)] = [
        (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]
    /// The symbols of the keys core/src/config/Trigger.zig's key_names gives with no character to show, by the character
    /// or AppKit's code for the key (NSUpArrowFunctionKey and the like).
    private static let keySymbols: [String: String] = [
        "\r": "↩", "\t": "⇥", "\u{8}": "⌫", "\u{1B}": "⎋", " ": String(localized: "Space"),
        "\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→",
        "\u{F728}": "⌦", "\u{F729}": "↖", "\u{F72B}": "↘", "\u{F72C}": "⇞", "\u{F72D}": "⇟",
    ]

    /// The key whose lines are the trusted domains, one each.
    static let trustedDomainKey = "link-trusted-domain"

    /// What opening address takes, against the trusted domains.
    func check(_ address: String) -> LinkCheck {
        LinkCheck(address, handle: handle)
    }

    /// Whether Option types as Alt in a key press with these modifiers. With both Option keys down, the right one is the
    /// one that counts, as in Ghostty.
    func optionIsAlt(_ flags: NSEvent.ModifierFlags) -> Bool {
        guard flags.contains(.option) else { return false }
        let right = flags.rawValue & Self.rightOptionBit != 0
        switch optionAsAlt {
        case UPAA_OPTION_AS_ALT_TRUE: return true
        case UPAA_OPTION_AS_ALT_LEFT: return !right
        case UPAA_OPTION_AS_ALT_RIGHT: return right
        default: return false
        }
    }

    /// The bit of the modifier flags that is set while the right Option key is down (NX_DEVICERALTKEYMASK in IOKit).
    private static let rightOptionBit: UInt = 0x40

    /// The terminal's default background in light or dark mode, as 0xRRGGBB.
    func background(dark: Bool) -> UInt32 {
        upaa_config_background(handle, dark)
    }

    /// The colors a terminal gets in light or dark mode, as 0xRRGGBB: the file's, and design A3's where it names none.
    /// nil when they cannot be read.
    func colors(dark: Bool) -> (foreground: UInt32, background: UInt32, palette: [UInt32])? {
        var colors = UpaaConfigColors()
        guard upaa_config_colors(handle, dark, &colors) else { return nil }
        let palette = withUnsafeBytes(of: colors.palette) { Array($0.bindMemory(to: UInt32.self)) }
        return (colors.foreground, colors.background, palette)
    }

    /// Whether the background the file names is dark, or nil if it names none (the two modes' backgrounds differ).
    var backgroundIsDark: Bool? {
        let rgb = background(dark: false)
        guard rgb == background(dark: true) else { return nil }
        // Rec. 709 luminance, from 0 to 255; below the middle (128) is dark.
        let luminance = 0.2126 * Double(rgb >> 16 & 0xff) + 0.7152 * Double(rgb >> 8 & 0xff) + 0.0722 * Double(rgb & 0xff)
        return luminance < 128
    }

    /// The user's file.
    static var fileURL: URL {
        let environment = ProcessInfo.processInfo.environment
        let base = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
        return base.appendingPathComponent("upaa/config")
    }

    /// Reads the user's file. Without one, every setting is the default.
    static func load() -> Config {
        guard let data = try? Data(contentsOf: fileURL) else { return Config() }
        return Config(text: String(decoding: data, as: UTF8.self))
    }

    /// Puts a `key = value` line for each value in the user's file, where its first line with the key was, in place of
    /// all of them; no values takes them out. For palette, only the lines of the given entry. Every other line stays as
    /// it is.
    static func save(_ key: String, _ values: [String], entry: Int? = nil) throws {
        try edit { lines in
            func matches(_ line: Data) -> Bool {
                guard Self.key(of: line) == key else { return false }
                // A palette line's value is the entry, then = and the color.
                let value = String(decoding: line, as: UTF8.self).split(separator: "=", maxSplits: 1).dropFirst().first
                return entry.map { value?.split(separator: "=").first?.trimmingCharacters(in: .whitespaces) == String($0) } ?? true
            }
            let at = lines.firstIndex(where: matches) ?? lines.count
            lines.removeAll(where: matches)
            lines.insert(contentsOf: values.map { Data("\(key) = \($0)".utf8) }, at: at)
        }
    }

    /// Settings' Restore Defaults: copies the user's file as it was to a new file beside it, named for the time
    /// (config.20261129-184500.bak), then takes every line of the keys out of it, in one write. Its other lines stay.
    /// Without a file every setting is already the default.
    static func restore(_ keys: Set<String>) throws {
        let url = fileURL.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let stamp = DateFormatter()
        // The same digits whatever calendar the Mac is set to.
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = backupStamp
        let backup = fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(fileURL.lastPathComponent).\(stamp.string(from: Date())).\(backupExtension)")
        try FileManager.default.copyItem(at: url, to: backup)
        try edit { lines in lines.removeAll { keys.contains(key(of: $0)) } }
    }

    /// The parts of a backup's name after the file's own: the time it was made, then the extension.
    private static let backupStamp = "yyyyMMdd-HHmmss"
    private static let backupExtension = "bak"

    /// What comes before = on a line, without the spaces around it.
    private static func key(of line: Data) -> String {
        String(decoding: line, as: UTF8.self).split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    /// Reads the user's file as lines, lets change edit them and writes them back. A link to the file is followed. The lines
    /// are bytes, so that one that is not UTF-8, which load reads past, stays as it is. A file that is there and cannot be
    /// read is left alone.
    private static func edit(_ change: (inout [Data]) -> Void) throws {
        let url = fileURL.resolvingSymlinksInPath(), newline = UInt8(ascii: "\n")
        var lines = try FileManager.default.fileExists(atPath: url.path)
            ? Data(contentsOf: url).split(separator: newline, omittingEmptySubsequences: false) : []
        if lines.last?.isEmpty == true { lines.removeLast() }
        change(&lines)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines + [Data()]).joined(separator: [newline])).write(to: url, options: .atomic)
    }

    /// The user's file, made empty first if there is none, so that an editor can open it.
    static func ensureFile() throws -> URL {
        let url = fileURL.resolvingSymlinksInPath()
        guard !FileManager.default.fileExists(atPath: url.path) else { return url }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        return url
    }
}
