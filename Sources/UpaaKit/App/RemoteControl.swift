import AppKit

/// The upaa command's way into the app from a pane (#65). With remote-control = true in the config, the app listens on
/// a Unix socket of its own (UPAA_SOCKET, which every pane's shell gets); `upaa list`, `focus`, `new-tab`, `split`,
/// `fold`, `color`, `notify`, `wait`, `read`, `close` and `send` send their arguments there and print what comes back. The
/// arguments are read here, on the app's side, only. A pane is named by its shell's process ID. Reading, typing into and
/// closing a pane follow what its tab is set to in the tab's menu, which asks in a sheet until it is set otherwise. So
/// does running a command in a new pane, by the tab that it is asked from.
final class RemoteControl {
    /// One per app, from its process ID, in the user's own temporary folder.
    static let path = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-\(getpid()).sock").path
    /// The app's windows, in the order they opened.
    var windows: () -> [TabbedWindow] = { [] }
    private var listener: SocketListener?
    private var connections: [ObjectIdentifier: SocketConnection] = [:]

    /// The most characters of a notification: more than any place that shows it has room for.
    private static let noticeLength = 500
    /// The exit code for a command that is not understood. The same as USAGE_CODE in scripts/upaa-launcher.sh, for
    /// upaa update.
    static let usageCode: UInt8 = 2
    /// How much is read from the socket at once.
    static let chunkSize = 64 * 1024
    /// A length in the request and the answer: 4 bytes, little-endian.
    static let lengthSize = MemoryLayout<UInt32>.size
    /// The answer starts with the exit code (1 byte) and the text's length.
    private static let answerHeader = 1 + lengthSize

    /// The length at the start of bytes, which hold at least lengthSize.
    static func length(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.prefix(lengthSize).enumerated().reduce(0) { $0 | Int($1.element) << (UInt8.bitWidth * $1.offset) }
    }

    /// The socket is open while this is true.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            listener = enabled ? SocketListener(path: Self.path) { [weak self] in self?.serve($0) } : nil
        }
    }

    init() {
        // The panes' shells take it from this process's environment. It is set while the socket is closed too, so that
        // turning remote control on later reaches the panes already open.
        setenv("UPAA_SOCKET", Self.path, 1)
        unlink(Self.path)
    }

    private func serve(_ fd: Int32) {
        var panes: [Int32: TerminalView] = [:]
        for window in windows() {
            for entry in window.panes { panes[entry.pane.session.pid] = entry.pane }
        }
        let caller = Self.caller(of: fd, among: panes)
        let connection = SocketConnection(fd: fd, onRequest: { [weak self] connection, arguments in
            self?.handle(arguments, from: connection, caller: caller)
        }, onEnd: { [weak self] connection in
            self?.connections[ObjectIdentifier(connection)] = nil
        })
        connections[ObjectIdentifier(connection)] = connection
    }

    /// The pane whose shell the command runs under: the socket's other end, or the nearest of its parents that is a
    /// pane's shell. The default for --pane, the sheet's words and the tab whose setting --run follows come from it.
    /// Whether a pane may be read, typed into or closed does not.
    private static func caller(of fd: Int32, among panes: [Int32: TerminalView]) -> TerminalView? {
        Processes.peer(of: fd).flatMap { Processes.line(from: $0).lazy.compactMap { panes[$0] }.first }
    }

    /// The commands that go to the app.
    private static let commands = ["list", "focus", "new-tab", "split", "fold", "color", "notify", "wait", "read", "close", "send"]
    /// Those that take a text, and those that open a pane.
    private static let withText = ["notify", "send"]
    private static let opening = ["new-tab", "split"]
    /// color's options, for the name's color and the background's (#302).
    private static let colorOptions: [String: WritableKeyPath<TabColors, TabColor?>] = [
        "--text": \.text, "--background": \.background,
    ]
    /// What color's options take for no color.
    private static let noColor = "none"
    private static let usage = """
        usage: upaa
               upaa update [--force] [TAG]
               upaa list
               upaa focus [--pane ID | --waiting]
               upaa new-tab [--in DIR] [--run COMMAND | --claude] [--pane ID]
               upaa split [--down] [--folded] [--in DIR] [--run COMMAND | --claude] [--pane ID]
               upaa fold [--pane ID]
               upaa color [--pane ID] [--text COLOR] [--background COLOR]
               upaa notify TEXT
               upaa wait --pane ID [--result] [--timeout SECONDS]
               upaa read [--pane ID]
               upaa read --last --pane ID
               upaa close [--pane ID]
               upaa send [--pane ID] [--enter] TEXT
               upaa -v | --version
               upaa -h | --help

        """
    /// What upaa -h prints, and what a command that is not understood gets.
    static var help: String {
        let colors = (TabColor.allCases.map(\.rawValue) + [noColor]).joined(separator: ", ")
        return usage + String(localized: "A pane's ID is its shell's process ID, as upaa list shows. Without --pane, the command acts on the pane it runs in.") + "\n"
            + String(localized: "new-tab and split start a shell in DIR, or else in the pane's directory, and run COMMAND or Claude Code in it.") + "\n"
            + String(localized: "split --folded opens the pane folded, as a chip at the bottom of the window. fold folds a pane, or opens a folded one again, and prints folded or open.") + "\n"
            + String(localized: "wait goes on until the pane's command ends, or its Claude Code finishes or needs you, and prints done, idle, asking or closed.") + "\n"
            + String(localized: "wait --result prints succeeded, or failed and the exit code, in place of done, in a shell that reports it (zsh and fish).") + "\n"
            + String(localized: "read prints the text on the pane's screen, without the scrollback. A line that the screen wrapped comes as one line.") + "\n"
            + String(localized: "read --last prints what the last command in another pane printed, or has printed so far, up to its last \(TypedLines.mostLines) lines, also out of view, after a line with the command and its exit code or still running (zsh and fish).") + "\n"
            + String(localized: "color colors the pane's tab: its name with --text and its background with --background. COLOR is one of \(colors).")
            + "\n"
    }

    private func handle(_ arguments: [String], from connection: SocketConnection, caller: TerminalView?) {
        var rest = arguments[...]
        let command = rest.popFirst() ?? ""
        var id: String?
        var waiting = false
        var down = false
        var folded = false
        var new = PaneStart()
        var enter = false
        var timeout: TimeInterval?
        var result = false
        var last = false
        var colors: [(part: WritableKeyPath<TabColors, TabColor?>, color: TabColor?)] = []
        var words: [String] = []
        let usage = {
            connection.answer(Self.usageCode, Self.help)
        }
        while let word = rest.popFirst() {
            if word == "--pane" {
                guard let value = rest.popFirst() else { return usage() }
                id = value
            } else if command == "focus", word == "--waiting" {
                waiting = true
            } else if word == "--down" {
                down = true
            } else if command == "split", word == "--folded" {
                folded = true
            } else if Self.opening.contains(command), word == "--in" || word == "--run" {
                guard let value = rest.popFirst(), !value.isEmpty else { return usage() }
                if word == "--in" { new.folder = value } else { new.run = value }
            } else if Self.opening.contains(command), word == "--claude" {
                new.claude = true
            } else if command == "wait", word == "--timeout" {
                guard let value = rest.popFirst().flatMap({ TimeInterval($0) }), value > 0 else { return usage() }
                timeout = value
            } else if command == "wait", word == "--result" {
                result = true
            } else if command == "read", word == "--last" {
                last = true
            } else if command == "send", word == "--enter" {
                enter = true
            } else if command == "color", let part = Self.colorOptions[word] {
                guard let value = rest.popFirst(), value == Self.noColor || TabColor(rawValue: value) != nil else {
                    return usage()
                }
                colors.append((part, TabColor(rawValue: value)))
            } else {
                words.append(word)
            }
        }
        guard Self.commands.contains(command), words.count == (Self.withText.contains(command) ? 1 : 0), !down || command == "split",
              colors.isEmpty == (command != "color"), !waiting && command != "notify" || id == nil, new.run == nil || !new.claude,
              command != "wait" && !last || id != nil
        else {
            return usage()
        }
        let windows = self.windows()
        if command == "list" { return connection.answer(0, Self.list(windows)) }

        if waiting {
            guard let longest = WaitingTab.order(windows.flatMap(\.waitingTabs)).first else {
                return connection.answer(1, "upaa: " + String(localized: "Claude is not waiting in any tab.") + "\n")
            }
            id = String(longest.pane)
        }
        let pane: TerminalView
        if let id {
            guard let found = windows.flatMap(\.panes).first(where: { String($0.pane.session.pid) == id })?.pane else {
                return connection.answer(1, "upaa: " + String(localized: "No pane \(id).") + "\n")
            }
            pane = found
        } else if let caller {
            pane = caller
        } else {
            let reason = command == "notify" ? String(localized: "Run this in an upaa pane.")
                : String(localized: "Name the pane with --pane: this process is not in an upaa pane.")
            return connection.answer(1, "upaa: \(reason)\n")
        }
        let gone = { connection.answer(1, "upaa: " + String(localized: "No pane \(String(pane.session.pid)).") + "\n") }
        guard let window = windows.first(where: { $0.contains(pane) }) else {
            return gone()
        }

        // Named before the question about the command, which shows it.
        if new.run != nil, new.folder == nil {
            new.folder = window.panes.first { $0.pane === pane }?.directory ?? NSHomeDirectory()
        }
        if let problem = new.problem { return connection.answer(1, "upaa: \(problem)\n") }
        let start: () -> Void = {
            // The folder may have gone while the sheet asked.
            if let problem = new.problem { return connection.answer(1, "upaa: \(problem)\n") }
            do {
                let opened = try command == "new-tab" ? window.openTab(after: pane, in: new.folder)
                    : window.split(pane, vertical: !down, in: new.folder, folded: folded)
                if let line = new.line { opened.session.write(line + TabbedWindow.enter) }
                connection.answer(0, "\(opened.session.pid)\n")
            } catch {
                let title = command == "new-tab" ? StartFailure.newTab : StartFailure.split
                connection.answer(1, "upaa: " + String(localized: "\(title). \(AppDelegate.reason(for: error, in: windows))") + "\n")
            }
        }

        switch command {
        case "focus":
            window.focus(pane)
            connection.answer(0, "")
        case "fold":
            if window.tab(of: pane)?.isFolded(pane) == true {
                window.unfold(pane)
                connection.answer(0, "open\n")
            } else if window.fold([pane]) {
                connection.answer(0, "folded\n")
            } else {
                connection.answer(1, "upaa: " + String(localized: "This is the tab’s only open pane.") + "\n")
            }
        case "new-tab" where new.run == nil, "split" where new.run == nil:
            start()
        case "color":
            window.paint(pane) { tab in
                for (part, color) in colors { tab[keyPath: part] = color }
            }
            connection.answer(0, "")
        case "notify":
            let line = Self.notice(words[0])
            guard !line.isEmpty else { return usage() }
            // From the pane it runs in only, whose tab's name it bears.
            pane.session.onNotify?("", line)
            connection.answer(0, "")
        case "wait":
            wait(for: pane, timeout: timeout, result: result, connection)
        default:
            let output = last ? LastOutput(of: pane, in: window, for: caller) : nil
            if last, output == nil { return connection.answer(1, "upaa: \(LastOutput.problem(in: pane))\n") }
            let question = last ? String(localized: "Allow reading what this pane’s last command printed?")
                : command == "read" ? String(localized: "Allow reading this pane’s screen?")
                : command == "close" ? String(localized: "Allow closing this pane?")
                : command == "send" ? String(localized: "Allow typing into this pane?")
                : String(localized: "Allow running this command in a new pane?")
            var detail = (new.run == nil ? String(localized: "Pane \(String(pane.session.pid)) in “\(pane.session.title ?? "upaa")”.")
                : String(localized: "It runs in the folder \(TypedText.visible(new.folder ?? "")).")) + "\n"
            detail += caller.map {
                String(localized: "Asked by pane \(String($0.session.pid)) in “\($0.session.title ?? "upaa")”.")
            } ?? String(localized: "Asked by an unknown process.")
            if let output { detail += "\n\n" + output.detail }
            // Whole, since it runs once allowed.
            if let run = new.run { detail += "\n\n" + TypedText.visible(run) }
            if command == "close", !pane.session.programs.isEmpty { detail += "\n\n" + EndingAlert.words(for: pane.session.programs) }
            let typed = command == "send" ? words[0] + (enter ? TabbedWindow.enter : "") : nil
            let asked = new.run == nil ? pane : PaneStart.asked(from: caller, opening: pane)
            let withdraw = (windows.first { $0.contains(asked) } ?? window).allow(asked, question, detail: detail, typing: typed) { allowed in
                connection.withdraw = nil
                guard connection.isOpen else { return }
                guard let allowed else {
                    return connection.answer(1, "upaa: " + String(localized: "The window is already asking something. Answer it, then try again.") + "\n")
                }
                guard allowed else {
                    return connection.answer(1, "upaa: " + String(localized: "The tab did not allow this.") + "\n")
                }
                guard window.contains(pane) else {
                    return gone()
                }
                switch command {
                case "new-tab", "split":
                    start()
                case "read":
                    let text = output?.printed ?? pane.session.plainText()
                    connection.answer(0, text.hasSuffix("\n") ? text : text + "\n")
                case "send" where enter:
                    Task { @MainActor in
                        let typed = await pane.session.submit(words[0]) { window.contains(pane) }
                        if typed { connection.answer(0, "") } else { gone() }
                    }
                case "send":
                    pane.session.write(words[0])
                    connection.answer(0, "")
                default:
                    // The answer goes first, since the command may run in the pane that closes.
                    connection.answer(0, "")
                    window.closeByItself(pane)
                }
            }
            if connection.isOpen { connection.withdraw = withdraw }
        }
    }

    /// Answers with how the pane ended (PaneWait), with its command's result if asked for, or closed once it is gone.
    private func wait(for pane: TerminalView, timeout: TimeInterval?, result: Bool, _ connection: SocketConnection) {
        let start = Date()
        let wait = PaneWait()
        let timer = Timer(timeInterval: PaneWait.interval, repeats: true) { [weak self, weak pane] _ in
            guard let pane, let entry = self?.windows().flatMap(\.panes).first(where: { $0.pane === pane }) else {
                return connection.answer(0, "closed\n")
            }
            if let ended = wait.look(claude: entry.claude, atPrompt: pane.session.isAtPrompt,
                                     command: result ? pane.session.lastCommand : nil, now: Date()) {
                connection.answer(0, ended + "\n")
            } else if let timeout, Date().timeIntervalSince(start) >= timeout {
                connection.answer(1, "upaa: " + String(localized: "The pane is still busy.") + "\n")
            }
        }
        // Also while a menu or an alert is open (#761).
        RunLoop.main.add(timer, forMode: .common)
        connection.withdraw = { timer.invalidate() }
    }

    /// One line per pane, tab-separated: its ID, its window and tab (from 1), * if it has the keyboard, its directory,
    /// the program it runs, its title, its size, and what the Claude Code in it is doing (ClaudeStatus.word). - stands for what
    /// is not known or not running.
    static func list(_ windows: [TabbedWindow]) -> String {
        var lines = ""
        for (number, window) in windows.enumerated() {
            for entry in window.panes {
                let session = entry.pane.session
                let size = entry.pane.gridSize
                let fields = [String(session.pid), String(number + 1), String(entry.tab + 1), entry.focused ? "*" : "-",
                              entry.directory ?? "", session.running ?? "", session.title ?? "", "\(size.cols)x\(size.rows)",
                              entry.claude?.word ?? ""]
                lines += fields.map { field in
                    field.isEmpty ? "-" : String(String.UnicodeScalarView(field.unicodeScalars.map { $0.breaksLine ? " " : $0 }))
                }.joined(separator: "\t") + "\n"
            }
        }
        return lines
    }

    /// The text of a notification: on one line, as a program's (OSC 9) comes, and no longer than noticeLength.
    static func notice(_ text: String) -> String {
        let line = text.unicodeScalars.split(whereSeparator: \.breaksLine).map { String($0) }.joined(separator: " ")
        return String(line.trimmingCharacters(in: .whitespaces).prefix(noticeLength))
    }

    // MARK: The command's side

    /// Runs the upaa command with arguments (the first not an option): sends them to the app whose pane it runs in,
    /// prints the answer, and returns the exit code.
    static func run(_ arguments: [String]) -> Int32 {
        func fail(_ message: String) -> Int32 {
            printError("upaa: \(message)\n")
            return 1
        }
        guard let command = arguments.first, commands.contains(command) else {
            printError(help)
            return Int32(usageCode)
        }
        guard let path = ProcessInfo.processInfo.environment["UPAA_SOCKET"], !path.isEmpty else {
            return fail(String(localized: "Run this in an upaa pane."))
        }
        // A folder is named from where the command runs, which the app does not know.
        var arguments = arguments
        if opening.contains(command) {
            for index in arguments.indices.dropFirst() where arguments[index - 1] == "--in" && !arguments[index].isEmpty {
                arguments[index] = URL(fileURLWithPath: arguments[index]).path
            }
        }
        do {
            let (code, text) = try exchange(arguments, at: path)
            // A reader that closed first, such as head, asked for no more, which is no failure of the command.
            guard writeAll(code == 0 ? STDOUT_FILENO : STDERR_FILENO, Array(text)) || errno == EPIPE else {
                return fail(String(cString: strerror(errno)))
            }
            return Int32(code)
        } catch let error as SocketError {
            switch error {
            case .closed:
                return fail(String(localized: "Remote control is off. Add “remote-control = true” to \(Config.fileURL.path)."))
            case .unanswered: return fail(String(localized: "upaa did not answer."))
            case .cutOff: return fail(String(localized: "The answer from upaa was cut off."))
            case .system(let code): return fail(String(cString: strerror(code)))
            }
        } catch {
            return fail(error.localizedDescription)
        }
    }

    /// Sends the arguments to the app's socket at path and waits for its answer: the exit code and the text to print.
    static func exchange(_ arguments: [String], at path: String) throws -> (code: UInt8, text: ArraySlice<UInt8>) {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.system(errno) }
        defer { Darwin.close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        guard withAddress(path, { connect(fd, $0, $1) }) == 0 else {
            throw errno == ENOENT || errno == ECONNREFUSED ? SocketError.closed : .system(errno)
        }
        // The request: its length (lengthSize), then each argument followed by a NUL.
        let payload: [UInt8] = arguments.flatMap { Array($0.utf8) + [0] }
        let length: [UInt8] = withUnsafeBytes(of: UInt32(payload.count).littleEndian) { Array($0) }
        guard writeAll(fd, length + payload) else { throw SocketError.system(errno) }
        // The answer, until the app closes the socket: the exit code (1 byte), the text's length (lengthSize), then
        // the text to print. Less than that means the app gave up on it, so nothing is printed.
        var answer: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { break }
            answer += chunk[..<n]
        }
        guard answer.count >= answerHeader else { throw SocketError.unanswered }
        guard answer.count == answerHeader + Self.length(answer[1...]) else { throw SocketError.cutOff }
        return (answer[0], answer[answerHeader...])
    }

    /// Prints text to standard error, if something still reads it. FileHandle's write throws an exception that Swift cannot
    /// catch when nothing does (#515).
    static func printError(_ text: String) {
        _ = writeAll(STDERR_FILENO, Array(text.utf8))
    }

    /// Calls body with the socket address for path, or returns nil if the path is too long for one.
    static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32? {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(size)
        return withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, size) } }
    }

    static func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
        var offset = 0
        while offset < bytes.count {
            let n = bytes[offset...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if n < 0, errno == EINTR { continue }
            guard n > 0 else { return false }
            offset += n
        }
        return true
    }
}
