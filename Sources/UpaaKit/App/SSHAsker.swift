import Foundation

/// The ssh that asks a question through upaa-askpass (#540), and what started it, as the kernel tells. Anything that runs
/// in a pane can reach upaa's socket, or start upaa-askpass with words of its own, so a question counts only when an
/// installed ssh started upaa-askpass, and is answered only while that ssh alone can read what it prints.
struct SSHAsker {
    let pid: pid_t
    /// The shell of the pane it runs in.
    let shell: pid_t
    /// What it runs for, such as "Claude Code › git fetch › ssh".
    let words: String
    /// Its whole command line, which has the host it connects to.
    let command: String

    /// Where macOS and the package managers keep their programs.
    private static let folders = ["/usr/bin/", "/opt/homebrew/", "/usr/local/", "/opt/local/", "/nix/store/"]
    /// git's options before its command that take the next word as their value.
    private static let gitOptions: Set<String> = [
        "-C", "-c", "--git-dir", "--work-tree", "--namespace", "--super-prefix", "--config-env", "--attr-source",
    ]

    /// Whether the file is an ssh that the user or macOS installed, not a program that only has its name.
    static func isSSH(_ path: String) -> Bool {
        (path as NSString).lastPathComponent == "ssh" && folders.contains { path.hasPrefix($0) }
    }

    /// Whether what helper prints reaches ssh and nothing else.
    static func isHeard(_ helper: pid_t, onlyBy ssh: pid_t) -> Bool {
        Processes.readers(ofOutputOf: helper) == [ssh]
    }

    /// The command lines of ssh, last, and of what started it, in the words for the box: Claude Code, git with its command,
    /// and ssh. The programs between them, such as shells, are left out.
    static func words(for commands: [[String]]) -> String {
        let named = commands.map { (name: (($0.first ?? "") as NSString).lastPathComponent, arguments: $0.dropFirst()) }
        var words: [String] = []
        // One that npm installed is a script, whose name comes after that of what runs it.
        if commands.contains(where: { $0.prefix(2).contains { ($0 as NSString).lastPathComponent == "claude" } }) {
            words.append("Claude Code")
        }
        // git starts itself again for a part of its work, so the first one has the command that was asked for.
        if let git = named.first(where: { $0.name == "git" }) {
            words.append(["git", gitCommand(git.arguments)].compactMap { $0 }.joined(separator: " "))
        }
        return (words + ["ssh"]).joined(separator: " › ")
    }

    /// git's command, such as fetch; nil without one, or with one that is not a plain word.
    private static func gitCommand(_ arguments: ArraySlice<String>) -> String? {
        var rest = arguments
        while let word = rest.popFirst() {
            if gitOptions.contains(word) {
                _ = rest.popFirst()
            } else if !word.hasPrefix("-") {
                return word.allSatisfy { $0.isASCII && $0.isLetter || $0 == "-" } ? word : nil
            }
        }
        return nil
    }
}

extension SSHAsker {
    /// The one that started helper, the process at the other end of the socket. nil unless helper is this app's own
    /// program, ssh started it, and both run in a pane, given by its shell.
    init?(helper: pid_t, shells: Set<pid_t>) {
        guard let own = Processes.path(of: getpid()), Processes.path(of: helper) == own else { return nil }
        let line = Processes.line(from: helper)
        guard line.count > 1, let path = Processes.path(of: line[1]), Self.isSSH(path),
              let end = line.firstIndex(where: { shells.contains($0) }), end > 1 else { return nil }
        self.init(pid: line[1], shell: line[end],
                  words: Self.words(for: line[1..<end].reversed().map(Processes.arguments(of:))),
                  command: TypedText.start(of: Processes.arguments(of: line[1]).joined(separator: " ")))
    }
}
