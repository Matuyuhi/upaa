import Foundation

/// The line under an ssh command that is set up to log in with a key on a short curve (#806): ed25519 or P-256, which NIST asks
/// to replace by the end of 2027. It comes before ssh prints anything, so it tells what the settings say, not which key the
/// server takes.
enum SSHKeyWarning {
    /// How often, and how many times, the program of a command that just started is looked for. Until it runs, the shell's own
    /// file does; for a builtin nothing else ever does.
    private static let pause = Duration.milliseconds(5)
    private static let tries = 20

    /// Warns in the session if the command that just started there is an ssh, and its destination was not told of today.
    static func check(_ session: TerminalSession, warned: WarnedHosts = WarnedHosts()) {
        Task { @MainActor [weak session] in
            guard let (pid, login) = await startedLogin(in: { session }) else { return }
            let found = await Task.detached { () -> (destination: String, keys: Set<SSHKeyKind>)? in
                guard let settings = login.settings(), !warned.contains(settings.destination, now: Date()),
                      let keys = login.keys(with: settings) else { return nil }
                return (settings.destination, keys)
            }.value
            guard let found, let line = line(for: found.keys), let session, session.foreground == pid,
                  session.warn(line) else { return }
            warned.add(found.destination, now: Date())
        }
    }

    /// The warning about the keys an ssh can log in with; nil with none, or when one of them is of another kind, since it may be
    /// the one that the server takes.
    static func line(for keys: Set<SSHKeyKind>) -> String? {
        let names: String
        switch keys {
        case [.ed25519]: names = "ed25519"
        case [.p256]: names = "P-256"
        case [.ed25519, .p256]: names = String(localized: "ed25519 and P-256")
        default: return nil
        }
        return "⚠ " + String(localized: "Set up to use \(names) keys. P-384 is recommended.")
    }

    /// The ssh that runs in the session's foreground; nil when something else was started.
    @MainActor
    private static func startedLogin(in session: () -> TerminalSession?) async -> (pid: pid_t, login: SSHLogin)? {
        for _ in 0..<tries {
            guard let session = session() else { return nil }
            if let pid = session.foreground, let program = Processes.path(of: pid), program != Processes.path(of: session.pid) {
                guard SSHAsker.isSSH(program), let folder = session.cwd else { return nil }
                return (pid, SSHLogin(program: program, arguments: Array(Processes.arguments(of: pid).dropFirst()), folder: folder,
                                      agent: session.sshAgent))
            }
            try? await Task.sleep(for: pause)
        }
        return nil
    }
}
