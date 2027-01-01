import Foundation

/// An ssh that was just started, and what it can log in with, asked of the programs it came with (#806). They connect to no
/// server and change nothing.
struct SSHLogin {
    /// The file it runs.
    let program: String
    /// What follows its name on the command line.
    let arguments: [String]
    let folder: String
    /// The agent in its shell's SSH_AUTH_SOCK, "" without one.
    let agent: String

    /// How long each program may take. An agent may wait for the user.
    private static let limit: TimeInterval = 2
    /// A file that is not there. ssh runs the commands of Match exec with SHELL, and with one that is not there it stops
    /// instead, so that they do not run once more for the warning.
    private static let noShell = "/var/empty/sh"

    /// nil when they cannot be told. With -E, ssh -G would write to the user's log too.
    func settings() -> SSHSettings? {
        guard !arguments.contains(where: { $0.hasPrefix("-") && $0.contains("E") }),
              let printed = run("ssh", ["-G"] + arguments) else { return nil }
        return SSHSettings(printed, shellsAgent: agent, folder: folder)
    }

    /// The kinds of all keys it can log in with; empty without any, and nil when one cannot be told.
    func keys(with settings: SSHSettings) -> Set<SSHKeyKind>? {
        var kinds: Set<SSHKeyKind> = []
        if let agent = settings.agent {
            // It fails without keys, and when nothing answers there, which is the same to ssh.
            guard let listed = run("ssh-add", ["-l"], agent: agent, mayFail: true) else { return nil }
            kinds.formUnion(listed.split(separator: "\n").map(SSHKeyKind.init(listed:)))
        }
        for file in settings.files {
            // The key itself can be in the agent or a security key only, with its public half here.
            guard let there = [file, file + ".pub"].first(where: FileManager.default.fileExists(atPath:)) else { continue }
            guard let listed = run("ssh-keygen", ["-l", "-f", there]) else { return nil }
            kinds.formUnion(listed.split(separator: "\n").map(SSHKeyKind.init(listed:)))
        }
        return kinds
    }

    /// What the program that came with the ssh prints; nil when it takes too long, or fails and may not.
    private func run(_ name: String, _ arguments: [String], agent: String? = nil, mayFail: Bool = false) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program).deletingLastPathComponent().appendingPathComponent(name)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        process.environment = ProcessInfo.processInfo.environment.merging(["SHELL": Self.noShell, "SSH_AUTH_SOCK": agent ?? self.agent]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let stop = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.limit, execute: stop)
        defer { stop.cancel() }
        guard let data = try? process.output(), process.terminationReason == .exit,
              mayFail || process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
