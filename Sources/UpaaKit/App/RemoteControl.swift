import AppKit

/// Whether the upaa command may read, type into and close a tab's panes (#65), and run a command in a new pane when it is
/// called from one of them (#405). Kept in memory only.
enum RemoteAccess: Int {
    case allow, ask, deny
}

/// The upaa command's way into the app from a pane (#65). With remote-control = true in the config, the app listens on
/// a Unix socket of its own (UPAA_SOCKET, which every pane's shell gets); `upaa list`, `focus`, `new-tab`, `split`,
/// `color`, `notify`, `wait`, `read`, `close` and `send` send their arguments there and print what comes back. The
/// arguments are read here, on the app's side, only. A pane is named by its shell's process ID. Reading, typing into and
/// closing a pane follow what its tab is set to in the tab's menu, which asks in a sheet until it is set otherwise. So
/// does running a command in a new pane, by the tab that it is asked from.
final class RemoteControl {
    /// One per app, from its process ID, in the user's own temporary folder.
    static let path = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-\(getpid()).sock").path
    /// The app's windows, in the order they opened.
    var windows: () -> [TabbedWindow] = { [] }
    private var listener: DispatchSourceRead?
    private var connections: [ObjectIdentifier: Connection] = [:]

    /// How many commands may wait to be accepted at once.
    private static let backlog: Int32 = 8
    /// How long an answer may wait for a command that does not read it.
    private static let answerTimeout = 10
    /// How many parents of the socket's other end are looked at for a pane's shell.
    private static let maxParents = 64
    /// The most characters of a notification: more than any place that shows it has room for.
    private static let noticeLength = 500
    /// The exit code for a command that is not understood. The same as USAGE_CODE in scripts/upaa-launcher.sh, for
    /// upaa update.
    static let usageCode: UInt8 = 2
    /// How much is read from the socket at once.
    fileprivate static let chunkSize = 64 * 1024
    /// A length in the request and the answer: 4 bytes, little-endian.
    fileprivate static let lengthSize = MemoryLayout<UInt32>.size
    /// The answer starts with the exit code (1 byte) and the text's length.
    private static let answerHeader = 1 + lengthSize

    /// The length at the start of bytes, which hold at least lengthSize.
    fileprivate static func length(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.prefix(lengthSize).enumerated().reduce(0) { $0 | Int($1.element) << (UInt8.bitWidth * $1.offset) }
    }

    /// The socket is open while this is true.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if enabled { start() } else { stop() }
        }
    }

    init() {
        // The panes' shells take it from this process's environment. It is set while the socket is closed too, so that
        // turning remote control on later reaches the panes already open.
        setenv("UPAA_SOCKET", Self.path, 1)
        unlink(Self.path)
    }

    private func start() {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        unlink(Self.path)
        // Only this user may connect (0600).
        let mask = umask(0o077)
        let bound = Self.withAddress(Self.path, { bind(fd, $0, $1) })
        umask(mask)
        guard bound == 0, listen(fd, Self.backlog) == 0 else {
            NSLog("upaa: cannot open %@: %s", Self.path, strerror(errno))
            Darwin.close(fd)
            return
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            self?.serve(client)
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        listener = source
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        unlink(Self.path)
    }

    private func serve(_ fd: Int32) {
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        // A command that is stopped and never goes on gives up its answer after this, instead of holding a thread.
        var limit = timeval(tv_sec: Self.answerTimeout, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var panes: [Int32: TerminalView] = [:]
        for window in windows() {
            for entry in window.panes { panes[entry.pane.session.pid] = entry.pane }
        }
        let caller = Self.caller(of: fd, among: panes)
        let connection = Connection(fd: fd, onRequest: { [weak self] connection, arguments in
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
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        var next: pid_t? = getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0 ? pid : nil
        for _ in 0..<maxParents {
            guard let current = next, current > 1 else { return nil }
            if let pane = panes[current] { return pane }
            var info = kinfo_proc()
            var length = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, current]
            guard sysctl(&mib, u_int(mib.count), &info, &length, nil, 0) == 0, length > 0 else { return nil }
            next = info.kp_eproc.e_ppid
        }
        return nil
    }

    /// The commands that go to the app.
    private static let commands = ["list", "focus", "new-tab", "split", "color", "notify", "wait", "read", "close", "send"]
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
               upaa split [--down] [--in DIR] [--run COMMAND | --claude] [--pane ID]
               upaa color [--pane ID] [--text COLOR] [--background COLOR]
               upaa notify TEXT
               upaa wait --pane ID [--result] [--timeout SECONDS]
               upaa read [--pane ID]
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
            + String(localized: "wait goes on until the pane's command ends, or its Claude Code finishes or needs you, and prints done, idle, asking or closed.") + "\n"
            + String(localized: "wait --result prints succeeded, or failed and the exit code, in place of done, in a shell that reports it (zsh and fish).") + "\n"
            + String(localized: "color colors the pane's tab: its name with --text and its background with --background. COLOR is one of \(colors).")
            + "\n"
    }

    private func handle(_ arguments: [String], from connection: Connection, caller: TerminalView?) {
        var rest = arguments[...]
        let command = rest.popFirst() ?? ""
        var id: String?
        var waiting = false
        var down = false
        var new = PaneStart()
        var enter = false
        var timeout: TimeInterval?
        var result = false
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
              command != "wait" || id != nil
        else {
            return usage()
        }
        let windows = self.windows()
        if command == "list" { return connection.answer(0, list(windows)) }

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
            let opened = command == "new-tab" ? window.openTab(after: pane, in: new.folder)
                : window.split(pane, vertical: !down, in: new.folder)
            guard let opened else { return connection.answer(1, "upaa: " + String(localized: "Could not start a shell.") + "\n") }
            if let line = new.line { opened.session.write(line + TabbedWindow.enter) }
            connection.answer(0, "\(opened.session.pid)\n")
        }

        switch command {
        case "focus":
            window.focus(pane)
            connection.answer(0, "")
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
            let question = command == "read" ? String(localized: "Allow reading this pane’s screen?")
                : command == "close" ? String(localized: "Allow closing this pane?")
                : command == "send" ? String(localized: "Allow typing into this pane?")
                : String(localized: "Allow running this command in a new pane?")
            var detail = (new.run == nil ? String(localized: "Pane \(String(pane.session.pid)) in “\(pane.session.title ?? "upaa")”.")
                : String(localized: "It runs in the folder \(TypedText.visible(new.folder ?? "")).")) + "\n"
            detail += caller.map {
                String(localized: "Asked by pane \(String($0.session.pid)) in “\($0.session.title ?? "upaa")”.")
            } ?? String(localized: "Asked by an unknown process.")
            if command == "send" { detail += "\n\n" + TypedText.start(of: enter ? words[0] + TabbedWindow.enter : words[0]) }
            // Whole, since it runs once allowed.
            if let run = new.run { detail += "\n\n" + TypedText.visible(run) }
            if command == "close", !pane.session.programs.isEmpty { detail += "\n\n" + TabbedWindow.ending(pane.session.programs) }
            let asked = new.run == nil ? pane : PaneStart.asked(from: caller, opening: pane)
            let withdraw = (windows.first { $0.contains(asked) } ?? window).allow(asked, question, detail: detail) { allowed in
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
                    let text = pane.session.plainText()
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
                    window.close(pane)
                }
            }
            if connection.isOpen { connection.withdraw = withdraw }
        }
    }

    /// Answers with how the pane ended (PaneWait), with its command's result if asked for, or closed once it is gone.
    private func wait(for pane: TerminalView, timeout: TimeInterval?, result: Bool, _ connection: Connection) {
        let start = Date()
        let wait = PaneWait()
        let timer = Timer.scheduledTimer(withTimeInterval: PaneWait.interval, repeats: true) { [weak self, weak pane] _ in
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
        connection.withdraw = { timer.invalidate() }
    }

    /// One line per pane, tab-separated: its ID, its window and tab (from 1), * if it has the keyboard, its directory,
    /// the program it runs, its title, its size, and what the Claude Code in it is doing (ClaudeStatus.word). - stands for what
    /// is not known or not running.
    private func list(_ windows: [TabbedWindow]) -> String {
        var lines = ""
        for (number, window) in windows.enumerated() {
            for entry in window.panes {
                let session = entry.pane.session
                let size = entry.pane.gridSize
                let fields = [String(session.pid), String(number + 1), String(entry.tab + 1), entry.focused ? "*" : "-",
                              entry.directory ?? "", session.running ?? "", session.title ?? "", "\(size.cols)x\(size.rows)",
                              entry.claude?.word ?? ""]
                lines += fields.map { field in
                    field.isEmpty ? "-" : field.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
                }.joined(separator: "\t") + "\n"
            }
        }
        return lines
    }

    /// The text of a notification: on one line, as a program's (OSC 9) comes, and no longer than noticeLength.
    static func notice(_ text: String) -> String {
        let breaks: Set<Unicode.GeneralCategory> = [.control, .lineSeparator, .paragraphSeparator]
        let line = text.unicodeScalars.split { breaks.contains($0.properties.generalCategory) }.map { String($0) }.joined(separator: " ")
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
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return fail(String(cString: strerror(errno))) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        guard withAddress(path, { connect(fd, $0, $1) }) == 0 else {
            guard errno == ENOENT || errno == ECONNREFUSED else { return fail(String(cString: strerror(errno))) }
            return fail(String(localized: "Remote control is off. Add “remote-control = true” to \(Config.fileURL.path)."))
        }
        // A folder is named from where the command runs, which the app does not know.
        var arguments = arguments
        if opening.contains(command) {
            for index in arguments.indices.dropFirst() where arguments[index - 1] == "--in" && !arguments[index].isEmpty {
                arguments[index] = URL(fileURLWithPath: arguments[index]).path
            }
        }
        // The request: its length (lengthSize), then each argument followed by a NUL.
        let payload: [UInt8] = arguments.flatMap { Array($0.utf8) + [0] }
        let length: [UInt8] = withUnsafeBytes(of: UInt32(payload.count).littleEndian) { Array($0) }
        guard writeAll(fd, length + payload) else {
            return fail(String(cString: strerror(errno)))
        }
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
        guard answer.count >= answerHeader else { return fail(String(localized: "upaa did not answer.")) }
        let count = Self.length(answer[1...])
        guard answer.count == answerHeader + count else { return fail(String(localized: "The answer from upaa was cut off.")) }
        // A reader that closed first, such as head, asked for no more, which is no failure of the command.
        guard writeAll(answer[0] == 0 ? STDOUT_FILENO : STDERR_FILENO, Array(answer[answerHeader...])) || errno == EPIPE else {
            return fail(String(cString: strerror(errno)))
        }
        return Int32(answer[0])
    }

    /// Prints text to standard error, if something still reads it. FileHandle's write throws an exception that Swift cannot
    /// catch when nothing does (#515).
    static func printError(_ text: String) {
        _ = writeAll(STDERR_FILENO, Array(text.utf8))
    }

    /// Calls body with the socket address for path, or returns nil if the path is too long for one.
    fileprivate static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32? {
        var address = sockaddr_un()
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(size)
        return withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, size) } }
    }

    fileprivate static func writeAll(_ fd: Int32, _ bytes: [UInt8]) -> Bool {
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

/// One run of the upaa command, from its request to its one answer. The command going away (Ctrl-C) ends it, and
/// takes down a sheet still asking.
private final class Connection {
    private let fd: Int32
    private let source: DispatchSourceRead
    private var bytes: [UInt8] = []
    private var asked = false
    private let onEnd: (Connection) -> Void
    /// The longest request taken, so that a stray client cannot fill the app's memory.
    private static let maxRequest = 1 << 20
    /// Takes down the sheet asking about this request, or ends its wait.
    var withdraw: (() -> Void)?
    private(set) var isOpen = true

    init(fd: Int32, onRequest: @escaping (Connection, [String]) -> Void, onEnd: @escaping (Connection) -> Void) {
        self.fd = fd
        self.onEnd = onEnd
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            var chunk = [UInt8](repeating: 0, count: RemoteControl.chunkSize)
            let n = read(fd, &chunk, chunk.count)
            guard n > 0 else { return self.end() }
            guard !self.asked else { return }
            self.bytes += chunk[..<n]
            let start = RemoteControl.lengthSize
            guard self.bytes.count >= start else { return }
            let length = RemoteControl.length(self.bytes[...])
            guard length <= Connection.maxRequest else { return self.answer(RemoteControl.usageCode, "upaa: request too long\n") }
            guard self.bytes.count >= start + length else { return }
            self.asked = true
            let arguments = self.bytes[start..<(start + length)].split(separator: 0, omittingEmptySubsequences: false)
                .dropLast().map { String(decoding: $0, as: UTF8.self) }
            onRequest(self, Array(arguments))
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
    }

    /// Sends the exit code, the text's length and the text (RemoteControl.run reads them), and closes the socket.
    func answer(_ code: UInt8, _ text: String) {
        let bytes = Array(text.utf8)
        end(sending: [code] + withUnsafeBytes(of: UInt32(bytes.count).littleEndian) { Array($0) } + bytes)
    }

    /// The bytes are written off the main thread, since a command that is stopped (Ctrl-Z) or does not read would
    /// otherwise hold the app once the answer is more than the socket holds.
    private func end(sending bytes: [UInt8] = []) {
        guard isOpen else { return }
        isOpen = false
        withdraw?()
        withdraw = nil
        onEnd(self)
        DispatchQueue.global().async { [fd, source] in
            _ = RemoteControl.writeAll(fd, bytes)
            source.cancel()
        }
    }
}
