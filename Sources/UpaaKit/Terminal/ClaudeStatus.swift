import Foundation

/// What a Claude Code running in a pane is doing (#72), from the status file it keeps per process in its config folder,
/// sessions/<pid>.json. The program name does not tell Claude Code apart: it runs as a file named after its version.
/// Ordered by how much it needs the user, so a tab with several takes the highest (max).
enum ClaudeStatus: Comparable {
    /// Its turn is over.
    case idle
    case working
    /// It asks for a permission or an answer.
    case asking
}

/// A Claude Code running in a pane: what it is doing, and the folder it works in.
struct ClaudeCode {
    /// Its process, so a pane can tell whether it is still the program in its foreground.
    let pid: Int32
    let status: ClaudeStatus
    /// Where it works now, which can differ from the shell's folder (#158); nil if unknown.
    let directory: String?

    /// ~/.claude, or CLAUDE_CONFIG_DIR.
    private static let config = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
        ?? NSHomeDirectory() + "/.claude")
    /// How much of the end of a transcript is read first for its folder, and at most, doubling in between: one entry
    /// with a large tool result can be hundreds of KB, and its folder comes after the result.
    private static let transcriptTail = (first: 64 << 10, most: 4 << 20)
    /// The folder in a transcript's entry, as Claude Code writes it (JSON with no spaces).
    private static let folderField = try! NSRegularExpression(pattern: #""cwd":("(?:[^"\\]|\\.)*")"#)

    private struct File: Decodable {
        let status: String?
        let sessionId: String?
        /// The folder it was started in.
        let cwd: String?
    }

    /// nil when the process with this ID is not Claude Code, or its file cannot be read.
    init?(pid: Int32) {
        let url = Self.config.appendingPathComponent("sessions/\(pid).json")
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data)
        else { return nil }
        self.pid = pid
        switch file.status {
        case "busy": status = .working
        case "waiting": status = .asking
        default: status = .idle
        }
        directory = file.sessionId.flatMap { Self.lastFolder(session: $0, started: file.cwd) } ?? file.cwd
    }

    /// Claude Code moves into a worktree, or to another folder with cd, for its tools only: neither its process's folder
    /// nor its status file changes. Each entry of its transcript, projects/<folder it was started in>/<session>.jsonl,
    /// has the folder it was written in, so the last one is where it works now.
    private static func lastFolder(session: String, started: String?) -> String? {
        guard let url = transcript(session: session, started: started),
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        var length = transcriptTail.first
        while true {
            let start = size > UInt64(length) ? size - UInt64(length) : 0
            guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return nil }
            let text = String(decoding: data, as: UTF8.self)
            if let match = folderField.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
               let range = Range(match.range(at: 1), in: text),
               let folder = try? JSONSerialization.jsonObject(with: Data(text[range].utf8), options: .fragmentsAllowed)
               as? String {
                return folder
            }
            guard start > 0, length < transcriptTail.most else { return nil }
            length *= 2
        }
    }

    /// The folder for a project is named after the folder it was started in, with each character other than an ASCII
    /// letter or digit made "-". A name too long for that is shortened, so only when no folder has that name is the
    /// file looked for in each: a session with no message yet has no transcript, and is then read every few seconds.
    private static func transcript(session: String, started: String?) -> URL? {
        let projects = config.appendingPathComponent("projects")
        let name = "\(session).jsonl"
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        if let started {
            let folder = String(started.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
            let named = projects.appendingPathComponent(folder)
            let url = named.appendingPathComponent(name)
            if exists(named) { return exists(url) ? url : nil }
        }
        return (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil))?
            .lazy.map { $0.appendingPathComponent(name) }.first(where: exists)
    }
}
