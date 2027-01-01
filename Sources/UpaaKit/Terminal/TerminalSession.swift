import AppKit
import CUpaaCore

/// Wraps the Zig-side terminal session (PTY, shell, libghostty-vt terminal).
final class TerminalSession {
    let handle: OpaquePointer
    private let events: Events
    /// Gives setColors the colors it names.
    var config: Config?
    /// The web addresses the session has printed, oldest first (readLinks).
    private(set) var links: [Link] = []

    /// The screen changed. Called on the main thread.
    var onWakeup: (() -> Void)? {
        get { events.onWakeup }
        set { events.onWakeup = newValue }
    }

    /// The shell exited. Called on the main thread.
    var onExit: (() -> Void)? {
        get { events.onExit }
        set { events.onExit = newValue }
    }

    /// The program set the title (read it with title). Called on the main thread.
    var onTitle: (() -> Void)? {
        get { events.onTitle }
        set { events.onTitle = newValue }
    }

    /// The program rang the bell (BEL). Called on the main thread.
    var onBell: (() -> Void)? {
        get { events.onBell }
        set { events.onBell = newValue }
    }

    /// A program's copy went onto the clipboard (OSC 52). Called on the main thread.
    var onCopy: (() -> Void)? {
        get { events.onCopy }
        set { events.onCopy = newValue }
    }

    /// A program asks for the clipboard (OSC 52 with "?", as Neovim's "+p does on the far side of ssh, #318) and waits
    /// for answerClipboardRead; the next one comes only after that answer. Called on the main thread.
    var onClipboardRead: (() -> Void)? {
        get { events.onClipboardRead }
        set { events.onClipboardRead = newValue }
    }

    /// A program sent a notification (OSC 9 or 777, #314): its title, "" without one, and its body. Of several that
    /// wait for the main thread, the newest. Called on the main thread.
    var onNotify: ((_ title: String, _ body: String) -> Void)? {
        get { events.onNotify }
        set { events.onNotify = newValue }
    }

    /// What a program reports of how far along it is (OSC 9;4, #314), nil with no report.
    struct Progress: Equatable {
        /// How much is done, 0 to 1; nil when the program does not say.
        var done: Double?
        var failed = false
    }

    /// What a program says it is doing (OSC 7501, #350), as libghostty-vt passes it on.
    struct Status {
        /// UPAA_STATUS_*.
        let status: UInt8
        /// UPAA_NEED_*: what it needs while blocked.
        let need: UInt8
        /// Its name, such as "claude-code"; "" without one.
        let app: String
        /// Its one line for people; "" without one. Untrusted text from the program, with no control characters.
        let message: String
    }

    /// The program's progress, until it takes the report off or the shell is back at its prompt (the window sets nil).
    var progress: Progress? {
        get { events.progress }
        set { events.progress = newValue }
    }

    /// progress changed by the program's report. Called on the main thread.
    var onProgress: (() -> Void)? {
        get { events.onProgress }
        set { events.onProgress = newValue }
    }

    /// The program said what it is doing (OSC 7501, #350). UPAA_STATUS_CLEAR takes the report off. Called on the main
    /// thread.
    var onStatus: ((Status) -> Void)? {
        get { events.onStatus }
        set { events.onStatus = newValue }
    }

    /// A command typed at the shell's prompt ended, in zsh and fish; nil when one started. Called on the main thread for
    /// each: only the shell can send these, one command after another, so they do not pile up there.
    var onCommand: ((CommandEnd?) -> Void)? {
        get { events.onCommand }
        set { events.onCommand = newValue }
    }

    /// How the last such command ended; nil while one runs or is stopped, once submit types the next, before the first,
    /// and in a shell that does not report them.
    var lastCommand: CommandEnd? { events.lastCommand }

    /// The columns and rows of the program's screen.
    private(set) var size: (cols: Int, rows: Int)

    /// If command is nil, starts the login shell; otherwise starts /bin/sh -c command. cwd nil starts in the home directory
    /// (or the current one for a command). screen is shown before the shell's output: history() of a closed tab opened again.
    /// The colors are libghostty-vt's until setColors; config gives the ones it names.
    /// Throws a StartFailure.
    init(cols: UInt16, rows: UInt16, command: String? = nil, cwd: String? = nil, screen: [UInt8] = [], config: Config? = nil) throws {
        let events = Events()
        var callbacks = UpaaSessionCallbacks(
            userdata: Unmanaged.passUnretained(events).toOpaque(),
            on_wakeup: { userdata in
                let events = Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue()
                DispatchQueue.main.async { events.onWakeup?() }
            },
            on_exit: { userdata in
                let events = Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue()
                DispatchQueue.main.async { events.onExit?() }
            },
            on_title: { userdata in
                let events = Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue()
                events.retitle()
            },
            on_bell: { userdata in
                Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue().ring()
            },
            // A program on the far side of ssh copies through the terminal (OSC 52): onto the clipboard, as Copy (#304).
            on_copy: { userdata, text, len in
                Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue()
                    .copy(String(decoding: UnsafeBufferPointer(start: text, count: len), as: UTF8.self))
            },
            on_notify: { userdata, title, titleLen, body, bodyLen in
                Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue().notify(
                    title: String(decoding: UnsafeBufferPointer(start: title, count: titleLen), as: UTF8.self),
                    body: String(decoding: UnsafeBufferPointer(start: body, count: bodyLen), as: UTF8.self))
            },
            on_progress: { userdata, progress, percent in
                Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue().report(progress, percent: percent)
            },
            on_clipboard_read: { userdata in
                let events = Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue()
                DispatchQueue.main.async { events.onClipboardRead?() }
            },
            on_status: { userdata, status, need, app, appLen, message, messageLen in
                let text = { String(decoding: UnsafeBufferPointer(start: $0, count: $1), as: UTF8.self) }
                Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue().said(
                    Status(status: status, need: need, app: text(app, appLen), message: text(message, messageLen)))
            },
            on_command: { userdata, typed, typedLen, code, ranMs in
                let events = Unmanaged<Events>.fromOpaque(userdata!).takeUnretainedValue()
                let end = typed.map {
                    CommandEnd(typed: String(decoding: UnsafeBufferPointer(start: $0, count: typedLen), as: UTF8.self),
                               code: Int(code), ran: TimeInterval(ranMs) / TimeInterval(MSEC_PER_SEC))
                }
                DispatchQueue.main.async {
                    events.lastCommand = end
                    events.onCommand?(end)
                }
            }
        )
        // A zsh or fish login shell reads upaa's startup files first, which mark the prompt so a resize can clear
        // it (#59, #69). nil outside the .app, where the files are not, so the shell starts as usual.
        let integrationDir = Bundle.main.path(forResource: "shell-integration", ofType: nil)
        var failure = UInt8(UPAA_START_OTHER)
        guard let handle = upaa_session_new(cols, rows, command, cwd, integrationDir, screen, screen.count, &callbacks, &failure)
        else { throw StartFailure(failure) }
        self.handle = handle
        self.events = events
        self.config = config
        isBlank = cwd == nil && screen.isEmpty
        size = (Int(cols), Int(rows))
    }

    /// Sets the default colors for light or dark mode: the config's, and design A3's where it names none.
    func setColors(dark: Bool) {
        upaa_session_set_colors(handle, config?.handle, dark)
    }

    deinit {
        // Waits for the read thread to exit, so no callbacks arrive after this point.
        upaa_session_free(handle)
    }

    /// Nothing was asked of it yet: its shell started at home on an empty screen, and nothing was typed or sent to it.
    private(set) var isBlank: Bool

    func write(_ text: String) {
        isBlank = false
        let bytes = Array(text.utf8)
        upaa_session_write(handle, bytes, bytes.count)
    }

    /// How long submit waits after the text, and after Return.
    private static let returnDelay = Duration.milliseconds(200)
    /// The last submit, which the next one waits for.
    private var lastSubmit: Task<Bool, Never>?

    /// Types text and presses Return. Return goes a moment after the text: Claude Code takes a long text for a paste
    /// together with a Return that comes with it, and does not send the message (#405). Texts submitted at once, by
    /// commands from several panes, go one after another. Gives false, and types no more, once the pane is not open.
    @MainActor
    func submit(_ text: String, while isOpen: @escaping @MainActor () -> Bool) async -> Bool {
        let submit = Task { [weak self, lastSubmit] () -> Bool in
            _ = await lastSubmit?.value
            for part in [text, TabbedWindow.enter] {
                guard let self, isOpen() else { return false }
                // The shell may take a moment to start it, and until then the one before it is not its result.
                self.events.lastCommand = nil
                self.write(part)
                try? await Task.sleep(for: Self.returnDelay)
            }
            return true
        }
        lastSubmit = submit
        return await submit.value
    }

    /// A key was pressed once. text is the character this key inputs (nil if none); with optionIsAlt, the one it inputs
    /// without Option, which goes after ESC.
    func key(code: UInt16, isRepeat: Bool, mods: UInt8, unshifted: UInt32, text: String?, optionIsAlt: Bool) {
        isBlank = false
        let bytes = text.map { Array($0.utf8) } ?? []
        bytes.withUnsafeBufferPointer { buffer in
            var event = UpaaKeyEvent(
                key_code: code,
                action: UInt8(isRepeat ? UPAA_KEY_REPEAT : UPAA_KEY_PRESS),
                mods: mods,
                unshifted_codepoint: unshifted,
                text: buffer.isEmpty ? nil : buffer.baseAddress,
                text_len: buffer.count,
                option_as_alt: optionIsAlt)
            upaa_session_key(handle, &event)
        }
    }

    /// Whether the program asked for mouse events (vim with mouse=a, htop, ...).
    var wantsMouse: Bool { upaa_session_wants_mouse(handle) }

    /// Sends a mouse event to the program. A wheel step is a press of button 4 (up), 5 (down),
    /// 6 (left) or 7 (right).
    func reportMouse(_ pointer: UpaaPointer) {
        var pointer = pointer
        upaa_session_report_mouse(handle, &pointer)
    }

    /// Tells the program that the pane took the keyboard or gave it up, if it asked to be told (DEC mode 1004).
    func reportFocus(_ gained: Bool) {
        upaa_session_report_focus(handle, gained)
    }

    /// Underlines the link that link(at:folders:) gives for the pointer until the next call; nil takes it off.
    /// Returns that link, and whether what is underlined changed.
    func underlineLink(at pointer: UpaaPointer?, folders: () -> [String]) -> (link: PrintedLink?, changed: Bool) {
        guard var pointer, let link = self.link(at: pointer, folders: folders) else {
            return (nil, upaa_session_underline_link(handle, nil, nil, 0))
        }
        let bytes = Array(link.text.utf8)
        return (link, upaa_session_underline_link(handle, &pointer, bytes, bytes.count))
    }

    /// The programs that show another computer's screen, whose paths are not this Mac's.
    private static let remotes: Set<String> = ["ssh", "mosh-client"]

    /// The link under the pointer, for Cmd-click: a hyperlink's target there, or one written in the word there. A relative
    /// path is looked for in folders, in their order.
    func link(at pointer: UpaaPointer, folders: () -> [String]) -> PrintedLink? {
        var pointer = pointer
        var at = 0
        let n = upaa_session_link_at(handle, &pointer, nil, 0, &at)
        guard n > 0 else { return nil }
        var out = [UInt8](repeating: 0, count: n)
        // Can be shorter than asked for: with the room to read the word whole, the core may take a part of it.
        let written = min(upaa_session_link_at(handle, &pointer, &out, out.count, &at), n)
        return PrintedLink(in: String(decoding: out[..<written], as: UTF8.self), at: at < written ? at : nil) {
            running.map(Self.remotes.contains) == true ? nil : folders()
        }
    }

    /// Whether any text is selected, cheaply: for menus and services that ask often.
    var hasSelection: Bool { upaa_session_has_selection(handle) }

    /// What Look Up shows for the pointer (the selected text under it, or the word there), and the viewport cell where
    /// it begins.
    func lookUp(at pointer: UpaaPointer) -> (text: String, col: Int, row: Int)? {
        var pointer = pointer
        var col: UInt16 = 0
        var row: UInt32 = 0
        let n = upaa_session_look_up(handle, &pointer, nil, 0, &col, &row)
        guard n > 0 else { return nil }
        var out = [UInt8](repeating: 0, count: n)
        let written = min(upaa_session_look_up(handle, &pointer, &out, out.count, &col, &row), n)
        return (String(decoding: out[..<written], as: UTF8.self), Int(col), Int(row))
    }

    /// Feeds a mouse event to text selection. Returns true while a drag past the top or bottom edge wants autoscroll ticks.
    func select(_ pointer: UpaaPointer) -> Bool {
        var pointer = pointer
        return upaa_session_select(handle, &pointer) != 0
    }

    /// Selects from one cell in view to another, with both.
    func select(from first: (col: Int, row: Int), to last: (col: Int, row: Int)) {
        upaa_session_select_cells(handle, UInt16(first.col), UInt32(first.row), UInt16(last.col), UInt32(last.row))
    }

    func selectAll() {
        upaa_session_select_all(handle)
    }

    func selectNone() {
        upaa_session_select_none(handle)
    }

    /// Starts the find bar's search through the screen and the scrollback, and selects the newest match. "" ends it.
    func find(_ text: String) {
        let bytes = Array(text.utf8)
        upaa_session_find(handle, bytes, bytes.count)
    }

    /// Selects the next older match, or the next newer one with back, scrolling to it.
    func findNext(back: Bool) {
        upaa_session_find_next(handle, back)
    }

    /// How many matches the search has found so far, and the selected one's place from the newest (1), 0 if none.
    var findCount: (selected: Int, total: Int) {
        var selected = 0
        let total = upaa_session_find_count(handle, &selected)
        return (selected, total)
    }

    enum PasteResult { case pasted, rejected, failed }

    /// Pastes text into the shell. .rejected means the text could run a command by itself; ask, then retry with allowUnsafe.
    func paste(_ text: String, allowUnsafe: Bool) -> PasteResult {
        isBlank = false
        let bytes = Array(text.utf8)
        switch Int(upaa_session_paste(handle, bytes, bytes.count, allowUnsafe)) {
        case UPAA_PASTE_PASTED: return .pasted
        case UPAA_PASTE_REJECTED: return .rejected
        default: return .failed
        }
    }

    /// Answers the program's clipboard read (onClipboardRead): with text when the user lets it read, with an empty
    /// clipboard when nil.
    func answerClipboardRead(_ text: String?) {
        guard let text else { return upaa_session_answer_clipboard_read(handle, nil, 0) }
        let bytes = Array(text.utf8)
        upaa_session_answer_clipboard_read(handle, bytes, bytes.count)
    }

    /// The selected text, or nil if nothing is selected.
    func selectionText() -> String? {
        let n = upaa_session_selection_text(handle, nil, 0)
        guard n > 0 else { return nil }
        var out = [UInt8](repeating: 0, count: n)
        _ = upaa_session_selection_text(handle, &out, out.count)
        return String(decoding: out, as: UTF8.self)
    }

    /// Moves the view through the scrollback by rows (up is negative).
    func scroll(rows: Int) {
        upaa_session_scroll(handle, UInt8(UPAA_SCROLL_ROWS), rows)
    }

    /// Turns the wheel by rows (up is negative): moves the view through the scrollback, or sends up and down keys to a
    /// full-screen program that does not ask for the mouse, such as less.
    func wheel(rows: Int) {
        upaa_session_scroll(handle, UInt8(UPAA_SCROLL_WHEEL), rows)
    }

    /// Moves the view by the shell's prompts (up is negative), where the shell marks them.
    func scroll(prompts: Int) {
        upaa_session_scroll(handle, UInt8(UPAA_SCROLL_PROMPTS), prompts)
    }

    /// Moves the view to the top of the scrollback, or back to the live screen at the bottom.
    func scroll(toTop top: Bool) {
        upaa_session_scroll(handle, UInt8(top ? UPAA_SCROLL_TOP : UPAA_SCROLL_BOTTOM), 0)
    }

    /// Puts a row of the scrollback, counted from its top, at the top of the view (the scroller dragged there).
    func scroll(toRow row: Int) {
        upaa_session_scroll(handle, UInt8(UPAA_SCROLL_ROW), row)
    }

    /// Erases the screen and the scrollback. Returns false while a full-screen program shows, which is left as it is, or
    /// while a sequence from the program is only partly read; pressing again once the output pauses erases it.
    func clear() -> Bool {
        let erased = upaa_session_clear(handle, true)
        if erased { clears += 1 }
        return erased
    }

    /// Whether clear() would erase now, for Edit > Clear Screen (#274).
    var canClear: Bool { upaa_session_clear(handle, false) }

    func resize(cols: UInt16, rows: UInt16, cellWidth: Int, cellHeight: Int) {
        size = (Int(cols), Int(rows))
        upaa_session_resize(handle, cols, rows, UInt32(cellWidth), UInt32(cellHeight))
    }

    /// Room for what each read below copies out of the session; more than fits is cut short.
    private enum Room {
        static let path = Int(PATH_MAX)
        static let name = 256
        /// A title, or the names of the programs.
        static let text = 1024
        static let screen = 64 * 1024
        /// The text printed between two reads of the links (every few seconds), of which the newest part is kept.
        static let printed = 1 << 20
        /// The screen and the scrollback kept for a closed tab, of which the newest whole lines are kept.
        static let history = 2 << 20
    }

    /// The shell's current directory, or nil if unknown. Programs it started (such as Claude Code) may be elsewhere.
    var cwd: String? {
        var out = [UInt8](repeating: 0, count: Room.path)
        let n = upaa_session_cwd(handle, &out, out.count)
        return n > 0 ? String(decoding: out.prefix(n), as: UTF8.self) : nil
    }

    /// How many bytes the program has sent. While it stays the same, the program is silent.
    var received: UInt64 { upaa_session_received(handle) }

    /// Another number once history() can give something else: the program printed, or clear() erased the screen.
    var changes: UInt64 { received + clears }
    private var clears: UInt64 = 0

    /// The agent that an ssh started in the shell asks for keys (its SSH_AUTH_SOCK); "" without one, and in a shell that does not
    /// report its commands.
    var sshAgent: String {
        var out = [UInt8](repeating: 0, count: Room.path)
        return String(decoding: out.prefix(upaa_session_ssh_agent(handle, &out, out.count)), as: UTF8.self)
    }

    /// Writes a line of upaa's own under the line of the command that runs, and returns whether it did: only while the command has
    /// printed nothing.
    func warn(_ line: String) -> Bool {
        let bytes = Array(line.utf8)
        return upaa_session_warn(handle, bytes, bytes.count)
    }

    /// The shell's process ID, which the upaa command names the pane by.
    var pid: Int32 { upaa_session_pid(handle) }

    /// The process ID of the program the shell is running in the foreground, or nil while the shell waits for input.
    var foreground: Int32? {
        let pid = upaa_session_foreground(handle)
        return pid > 0 ? pid : nil
    }

    /// The program the shell is running in the foreground (such as vim or claude), "" if its name cannot be read, or nil
    /// while the shell itself waits for input.
    var running: String? {
        var out = [UInt8](repeating: 0, count: Room.name)
        let n = upaa_session_running(handle, &out, out.count)
        return n < 0 ? nil : String(decoding: out.prefix(n), as: UTF8.self).plainLine
    }

    /// Whether the terminal hides what is typed, as while sudo or ssh asks for a password.
    var hidesInput: Bool { upaa_session_hides_input(handle) }

    /// Whether the shell waits for a command at its prompt: not while it still starts, or runs something.
    var isAtPrompt: Bool { upaa_session_at_prompt(handle) }

    /// The programs on the terminal other than the shell: the one in the foreground, and jobs in the background or
    /// stopped, which closing also ends. A name is "" if it cannot be read. Empty while only the shell is there.
    var programs: [String] {
        var out = [UInt8](repeating: 0, count: Room.text)
        let n = upaa_session_programs(handle, &out, out.count)
        return out.prefix(n).split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            .dropLast().map { String(decoding: $0, as: UTF8.self).plainLine }
    }

    /// The title the program set (OSC 0 or 2), or nil if it set none.
    var title: String? {
        var out = [UInt8](repeating: 0, count: Room.text)
        let n = upaa_session_title(handle, &out, out.count)
        let title = String(decoding: out.prefix(n), as: UTF8.self).plainLine
        return title.isEmpty ? nil : title
    }

    /// What the pane is called: its title, or else the program it runs.
    var name: String { title ?? running.flatMap { $0.isEmpty ? nil : $0 } ?? "upaa" }

    /// Plain text of the screen, with wrapped lines joined.
    func plainText() -> String {
        var out = [UInt8](repeating: 0, count: Room.screen)
        let n = upaa_session_plain_text(handle, &out, out.count)
        return n >= 0 ? String(decoding: out.prefix(min(n, out.count)), as: UTF8.self) : ""
    }

    /// The screen and the scrollback above it as VT sequences, with colors, to show again in a closed tab opened again.
    /// It takes milliseconds for a long one, and may be called off the main thread.
    func history() -> [UInt8] {
        // Most are far shorter than the room, so it is not filled in beforehand.
        [UInt8](unsafeUninitializedCapacity: Room.history) { room, count in
            count = upaa_session_history(handle, room.baseAddress!, room.count)
        }
    }

    /// Where the addresses are looked for in what the sessions printed: tens of milliseconds for a long log, which would
    /// hold up the main thread (#88). One queue, so each session's reads are added in order.
    private static let linkSearch = DispatchQueue(label: "com.matuyuhi.upaa.links", qos: .utility)

    /// Adds the web addresses printed since the previous call to links, then calls found on the main thread. Nothing is
    /// called if nothing was printed.
    func readLinks(then found: @escaping () -> Void) {
        // The text since the previous call, as VT sequences so that hyperlinks come with it. Of more than fits, the
        // newest part. Most reads have nothing, so the room is not filled in beforehand.
        let out = [UInt8](unsafeUninitializedCapacity: Room.printed) { room, count in
            count = upaa_session_new_text(handle, room.baseAddress!, room.count)
        }
        guard !out.isEmpty else { return }
        let now = Date()
        Self.linkSearch.async {
            let addresses = Links.find(in: String(decoding: out, as: UTF8.self))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                Links.add(addresses, to: &self.links, now: now)
                found()
            }
        }
    }

    /// true if the screen has changed since the previous call.
    func takeDirty() -> Bool {
        upaa_session_take_dirty(handle)
    }

    /// Receiver for notifications passed from the Zig thread. It must live longer than the session, so it is a separate object
    /// (a notification queued on the main thread may run after the session has been freed).
    private final class Events {
        var onWakeup: (() -> Void)?
        var onExit: (() -> Void)?
        var onTitle: (() -> Void)?
        var onBell: (() -> Void)?
        var onCopy: (() -> Void)?
        var onClipboardRead: (() -> Void)?
        var onNotify: ((_ title: String, _ body: String) -> Void)?
        var onProgress: (() -> Void)?
        var onStatus: ((Status) -> Void)?
        var onCommand: ((CommandEnd?) -> Void)?
        /// On the main thread only.
        var lastCommand: CommandEnd?
        /// As the last report has it, also before onProgress is called for that one. The main thread sets it too.
        var progress: Progress? {
            get { lock.withLock { latest } }
            set { lock.withLock { latest = newValue } }
        }
        private var latest: Progress?
        /// A bell, a title, a copy, a notification, a progress report or a status waits for the main thread, which takes those
        /// until then as one, so a program that rings thousands of times (yes $'\a', a binary printed, #270), sets its
        /// title many times in one read (#300) or copies many times (#320) does not pile them up there.
        private let lock = NSLock()
        private var bellQueued = false
        private var titleQueued = false
        private var progressQueued = false
        /// The newest copy that waits for the main thread, the only one of them that reaches the clipboard, and the
        /// newest notification, likewise.
        private var copied: String?
        private var notice: (title: String, body: String)?
        private var status: Status?

        /// Called from the read thread for each bell.
        func ring() {
            once(\.bellQueued) { $0.onBell?() }
        }

        /// Called from the read thread for each title the program sets.
        func retitle() {
            once(\.titleQueued) { $0.onTitle?() }
        }

        /// Called from the read thread for each copy a program makes: onto the clipboard, as Copy, then onCopy.
        func copy(_ text: String) {
            newest(\.copied, text) { events, text in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                events.onCopy?()
            }
        }

        /// Called from the read thread for each notification a program sends.
        func notify(title: String, body: String) {
            newest(\.notice, (title: title, body: body)) { $0.onNotify?($1.title, $1.body) }
        }

        /// Called from the read thread for each progress report. One that fails or pauses without a percentage stays
        /// where the last report had it, or is a whole line.
        func report(_ progress: UInt8, percent: Int8) {
            lock.withLock {
                let done = percent < 0 ? latest?.done ?? 1 : Double(percent) / 100
                switch Int(progress) {
                case UPAA_PROGRESS_PERCENT, UPAA_PROGRESS_PAUSED: latest = Progress(done: done)
                case UPAA_PROGRESS_FAILED: latest = Progress(done: done, failed: true)
                case UPAA_PROGRESS_BUSY: latest = Progress()
                default: latest = nil
                }
            }
            once(\.progressQueued) { $0.onProgress?() }
        }

        /// Called from the read thread for each report of what the program is doing.
        func said(_ status: Status) {
            newest(\.status, status) { $0.onStatus?($1) }
        }

        /// Keeps value as the newest of its kind that waits for the main thread, which takes it with call.
        private func newest<Value>(_ waiting: ReferenceWritableKeyPath<Events, Value?>, _ value: Value,
                                   _ call: @escaping (Events, Value) -> Void) {
            lock.lock()
            let queued = self[keyPath: waiting] != nil
            self[keyPath: waiting] = value
            lock.unlock()
            guard !queued else { return }
            DispatchQueue.main.async { [self] in
                lock.lock()
                let value = self[keyPath: waiting]
                self[keyPath: waiting] = nil
                lock.unlock()
                if let value { call(self, value) }
            }
        }

        private func once(_ queued: ReferenceWritableKeyPath<Events, Bool>, _ call: @escaping (Events) -> Void) {
            lock.lock()
            defer { lock.unlock() }
            guard !self[keyPath: queued] else { return }
            self[keyPath: queued] = true
            DispatchQueue.main.async { [self] in
                lock.lock()
                self[keyPath: queued] = false
                lock.unlock()
                call(self)
            }
        }
    }
}
