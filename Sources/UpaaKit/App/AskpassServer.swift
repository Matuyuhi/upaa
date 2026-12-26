import AppKit

/// The app's side of upaa-askpass (#540): a Unix socket of its own (UPAA_ASKPASS_SOCKET, which every pane's shell gets),
/// where the questions of the ssh's that Claude Code runs arrive. Each shows in a box over the pane its ssh runs in, and
/// only the answer typed there goes back, while that ssh alone can read it. It is kept nowhere: not in the config, the logs, the environment
/// or what the upaa command prints. A question that no ssh in a pane asks is refused (SSHAsker).
final class AskpassServer {
    /// One per app, from its process ID, in the user's own temporary folder.
    private static let path = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-\(getpid())-askpass.sock").path
    /// The app's windows, in the order they opened.
    var windows: () -> [TabbedWindow] = { [] }
    private var listener: SocketListener?
    private var connections: [ObjectIdentifier: SocketConnection] = [:]
    /// The ssh's whose question the user cancelled, until they end: ssh would go on to ask for a password, three times.
    private var cancelled: [pid_t: DispatchSourceProcess] = [:]

    /// The socket is open while this is true.
    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            listener = enabled ? SocketListener(path: Self.path) { [weak self] in self?.serve($0) } : nil
        }
    }

    init() {
        setenv(Askpass.socketVariable, Self.path, 1)
    }

    private func serve(_ fd: Int32) {
        let connection = SocketConnection(fd: fd, onRequest: { [weak self] connection, words in
            self?.ask(words, for: Processes.peer(of: fd), connection)
        }, onEnd: { [weak self] connection in
            self?.connections[ObjectIdentifier(connection)] = nil
        })
        connections[ObjectIdentifier(connection)] = connection
    }

    /// words are ssh's question and its kind, from the process helper.
    private func ask(_ words: [String], for helper: pid_t?, _ connection: SocketConnection) {
        let panes = Dictionary(windows().flatMap(\.panes).map { ($0.pane.session.pid, $0.pane) }, uniquingKeysWith: { $1 })
        guard words.count == 2, let helper, let asker = SSHAsker(helper: helper, shells: Set(panes.keys)),
              cancelled[asker.pid] == nil, let pane = panes[asker.shell] else { return connection.answer(1, "") }
        let question = SSHQuestion(words[0], hint: words[1])
        // ssh reads no answer to a notice.
        guard question.kind == .notice || SSHAsker.isHeard(helper, onlyBy: asker.pid) else { return connection.answer(1, "") }
        let takeBack = pane.questions.ask(question, by: asker) { [weak self] answer in
            // Looked at again, since the question may have waited for long.
            if let answer, SSHAsker.isHeard(helper, onlyBy: asker.pid) { return connection.answer(0, answer) }
            if question.kind != .notice, connection.isOpen { self?.cancel(asker.pid) }
            connection.answer(1, "")
        }
        // An ssh that is killed leaves upaa-askpass behind, so the question goes with it.
        let end = DispatchSource.makeProcessSource(identifier: asker.pid, eventMask: .exit, queue: .main)
        end.setEventHandler { connection.answer(1, "") }
        end.resume()
        connection.withdraw = {
            end.cancel()
            takeBack()
        }
    }

    /// Refuses what else the ssh asks.
    private func cancel(_ ssh: pid_t) {
        let end = DispatchSource.makeProcessSource(identifier: ssh, eventMask: .exit, queue: .main)
        end.setEventHandler { [weak self] in self?.cancelled[ssh] = nil }
        end.resume()
        cancelled[ssh] = end
    }
}
