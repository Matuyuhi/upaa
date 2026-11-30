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
    /// The session to resume it with (#146); nil until it has a transcript, which its first message starts.
    let session: String?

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
        let transcript = file.sessionId.flatMap { Self.transcript(session: $0, started: file.cwd) }
        directory = transcript.flatMap(Self.lastFolder) ?? file.cwd
        session = transcript == nil ? nil : file.sessionId
    }

    /// What starts Claude Code in a shell, resuming the session when it has one. The session is typed into the shell, so
    /// only a session ID's own shape is let through.
    static func command(resuming session: String? = nil) -> String {
        guard let session, UUID(uuidString: session) != nil else { return "claude" }
        return "claude --resume \(session)"
    }

    /// The folders Claude Code was started in that still exist, by when each was last used, newest first: a project's
    /// newest transcript has it in its first entries.
    static func recentFolders(limit: Int) -> [String] {
        let files = FileManager.default
        let projects = (try? files.contentsOfDirectory(at: config.appendingPathComponent("projects"),
                                                       includingPropertiesForKeys: nil)) ?? []
        let used = projects.map(transcripts(in:)).filter { !$0.isEmpty }.sorted { $0[0].used > $1[0].used }
        var folders: [String] = []
        for transcripts in used where folders.count < limit {
            let name = transcripts[0].url.deletingLastPathComponent().lastPathComponent
            // A transcript can be empty, or start in a folder gone since, such as a worktree.
            let folder = transcripts.lazy.compactMap { firstFolder(in: $0.url).map { project($0, named: name) } }
                .first { files.fileExists(atPath: $0) }
            if let folder, !folders.contains(folder) { folders.append(folder) }
        }
        return folders
    }

    /// A project's transcripts, newest first.
    private static func transcripts(in project: URL) -> [(url: URL, used: Date)] {
        let key = URLResourceKey.contentModificationDateKey
        let urls = (try? FileManager.default.contentsOfDirectory(at: project, includingPropertiesForKeys: [key])) ?? []
        var found: [(url: URL, used: Date)] = []
        for url in urls where url.pathExtension == "jsonl" {
            if let used = try? url.resourceValues(forKeys: [key]).contentModificationDate { found.append((url, used)) }
        }
        return found.sorted { $0.used > $1.used }
    }

    /// The folder in a transcript's first entries.
    private static func firstFolder(in transcript: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: transcript) else { return nil }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: transcriptTail.first)) ?? Data()
        return folder(in: String(decoding: data, as: UTF8.self), last: false)
    }

    /// The folder Claude Code named a project after: the folder or one above it, such as the repository of a worktree a
    /// session started in. The folder itself when none matches, as for a name Claude Code shortened.
    private static func project(_ folder: String, named name: String) -> String {
        var url = URL(fileURLWithPath: folder)
        while url.path != "/" {
            if projectName(of: url.path) == name { return url.path }
            url.deleteLastPathComponent()
        }
        return folder
    }

    /// A project's folder is named after the folder it was started in, with each character other than an ASCII letter or
    /// digit made "-".
    private static func projectName(of folder: String) -> String {
        String(folder.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }

    /// The folder in the first or the last entry of text that has one.
    private static func folder(in text: String, last: Bool) -> String? {
        let matches = folderField.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let match = last ? matches.last : matches.first, let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(text[range].utf8), options: .fragmentsAllowed) as? String
    }

    /// Claude Code moves into a worktree, or to another folder with cd, for its tools only: neither its process's folder
    /// nor its status file changes. Each entry of its transcript, projects/<folder it was started in>/<session>.jsonl,
    /// has the folder it was written in, so the last one is where it works now.
    private static func lastFolder(in url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        var length = transcriptTail.first
        while true {
            let start = size > UInt64(length) ? size - UInt64(length) : 0
            guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return nil }
            let text = String(decoding: data, as: UTF8.self)
            if let folder = folder(in: text, last: true) { return folder }
            guard start > 0, length < transcriptTail.most else { return nil }
            length *= 2
        }
    }

    /// A name too long for projectName is shortened, so only when no folder has that name is the file looked for in
    /// each: a session with no message yet has no transcript, and is then read every few seconds.
    private static func transcript(session: String, started: String?) -> URL? {
        let projects = config.appendingPathComponent("projects")
        let name = "\(session).jsonl"
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        if let started {
            let named = projects.appendingPathComponent(projectName(of: started))
            let url = named.appendingPathComponent(name)
            if exists(named) { return exists(url) ? url : nil }
        }
        return (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil))?
            .lazy.map { $0.appendingPathComponent(name) }.first(where: exists)
    }
}
