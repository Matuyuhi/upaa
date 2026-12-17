import CUpaaCore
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

/// What Claude Code says it is doing (OSC 7501, #350), as soon as it says, also on the far side of ssh: its status, and
/// while it asks, what for and its one line about it.
struct ClaudeReport {
    /// What it asks the user for; unsaid when it did not say.
    enum Need {
        case unsaid, permission, answer, login
    }

    let status: ClaudeStatus
    let need: Need
    /// Its line, such as the command it asks to run; "" without one, and while it does not ask.
    let message: String

    /// The name Claude Code gives itself when it says what it is doing.
    private static let app = "claude-code"

    /// nil for another program's report, and for one taken off. Its turn done or failed is a turn over.
    init?(_ said: TerminalSession.Status) {
        guard said.app == Self.app else { return nil }
        switch Int(said.status) {
        case UPAA_STATUS_WORKING: status = .working
        case UPAA_STATUS_BLOCKED: status = .asking
        case UPAA_STATUS_IDLE, UPAA_STATUS_DONE, UPAA_STATUS_FAILED: status = .idle
        default: return nil
        }
        guard status == .asking else {
            need = .unsaid
            message = ""
            return
        }
        need = switch Int(said.need) {
        case UPAA_NEED_PERMISSION: .permission
        case UPAA_NEED_ANSWER: .answer
        case UPAA_NEED_LOGIN: .login
        default: .unsaid
        }
        // Shown outside the terminal, so invisible formatting, such as a change of direction, is taken out, as
        // libghostty-vt asks.
        message = String(String.UnicodeScalarView(said.message.unicodeScalars.filter {
            $0.properties.generalCategory != .format
        }))
    }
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
    /// Its transcript and how much of it was read for directory (whole lines), so the next read takes only what was
    /// added (#161).
    private let read: (transcript: URL, size: UInt64)?

    /// ~/.claude, or CLAUDE_CONFIG_DIR.
    private static let config = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
        ?? NSHomeDirectory() + "/.claude")
    /// How much of the end of a transcript is read first for its folder, and at most, doubling in between: one entry
    /// with a large tool result can be hundreds of KB, and its folder comes after the result.
    private static let transcriptTail = (first: 64 << 10, most: 4 << 20)
    /// The folder in a transcript's entry, as Claude Code writes it (JSON with no spaces).
    private static let folderField = try! NSRegularExpression(pattern: #""cwd":("(?:[^"\\]|\\.)*")"#)
    /// The name given with /rename, written again now and then as the session goes on.
    private static let customTitleField = try! NSRegularExpression(pattern: #""customTitle":("(?:[^"\\]|\\.)*")"#)
    /// The title Claude Code gives a session after its first reply, written again now and then as the session goes on.
    private static let titleField = try! NSRegularExpression(pattern: #""aiTitle":("(?:[^"\\]|\\.)*")"#)
    /// The last message sent, which stands for the title of a session that has none (a short one).
    private static let promptField = try! NSRegularExpression(pattern: #""lastPrompt":("(?:[^"\\]|\\.)*")"#)

    /// A session used before, for File > Open Past Claude Session (#148).
    struct Past {
        let session: String
        /// The name given with /rename, or else Claude Code's title, or else the last message sent; "" with none.
        let title: String
        /// Where it was started.
        let folder: String
        let used: Date
    }

    /// The file Claude Code keeps the name given with /rename in, beside the transcript, so the name is found when it is
    /// in neither end of a long one.
    private struct Renamed: Decodable {
        let customTitle: String
    }

    private struct File: Decodable {
        let status: String?
        let sessionId: String?
        /// The folder it was started in.
        let cwd: String?
    }

    /// nil when the process with this ID is not Claude Code, or its file cannot be read. With the read before (last),
    /// only what its transcript got since is read: most of the time nothing, while Claude Code waits.
    init?(pid: Int32, after last: ClaudeCode? = nil) {
        let url = Self.config.appendingPathComponent("sessions/\(pid).json")
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data)
        else { return nil }
        self.pid = pid
        switch file.status {
        case "busy": status = .working
        case "waiting": status = .asking
        default: status = .idle
        }
        // The same session as before (not one /clear or /resume started) goes on in the same transcript.
        let earlier = last.flatMap { $0.pid == pid && $0.session == file.sessionId ? $0 : nil }
        let transcript = earlier?.read?.transcript
            ?? file.sessionId.flatMap { Self.transcript(session: $0, started: file.cwd) }
        let found = transcript.flatMap { Self.lastFolder(in: $0, after: earlier?.read?.size ?? 0) }
        read = transcript.flatMap { url in found.map { (transcript: url, size: $0.size) } }
        directory = found?.folder ?? earlier?.directory ?? file.cwd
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

    /// The sessions used before, newest first, at most limit, each started in a folder that still exists.
    static func pastSessions(limit: Int) -> [Past] {
        let root = config.appendingPathComponent("projects")
        let projects = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var all: [(name: String, url: URL, used: Date)] = []
        for project in projects {
            all += transcripts(in: project).map { (project.lastPathComponent, $0.url, $0.used) }
        }
        all.sort { $0.used > $1.used }
        var found: [Past] = []
        for transcript in all where found.count < limit {
            let session = transcript.url.deletingPathExtension().lastPathComponent
            guard UUID(uuidString: session) != nil, let started = firstFolder(in: transcript.url) else { continue }
            let folder = project(started, named: transcript.name)
            guard FileManager.default.fileExists(atPath: folder) else { continue }
            found.append(Past(session: session, title: title(in: transcript.url), folder: folder, used: transcript.used))
        }
        return found
    }

    /// The name given with /rename, or else the newest title, or else the last message sent: near the transcript's end, or
    /// else near its start.
    private static func title(in transcript: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: transcript) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let length = UInt64(transcriptTail.first)
        try? handle.seek(toOffset: size > length ? size - length : 0)
        let tail = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
        try? handle.seek(toOffset: 0)
        let head = String(decoding: (try? handle.read(upToCount: transcriptTail.first)) ?? Data(), as: UTF8.self)
        // As Claude Code picks it: the newest name near the end, or else the file beside the transcript, or else near
        // the start. One taken back (empty) leaves the title.
        let beside = transcript.deletingPathExtension().appendingPathComponent("custom-title.json")
        let renamed = value(of: customTitleField, in: tail, last: true)
            ?? (try? Data(contentsOf: beside)).flatMap { try? JSONDecoder().decode(Renamed.self, from: $0).customTitle }
            ?? value(of: customTitleField, in: head, last: true)
        if let renamed, !renamed.isEmpty { return renamed }
        for field in [titleField, promptField] {
            if let title = value(of: field, in: tail, last: true) ?? value(of: field, in: head, last: true) { return title }
        }
        return ""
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
        return value(of: folderField, in: String(decoding: data, as: UTF8.self), last: false)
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

    /// The string in the first or the last entry of text that has the field.
    private static func value(of field: NSRegularExpression, in text: String, last: Bool) -> String? {
        let matches = field.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard let match = last ? matches.last : matches.first, let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(text[range].utf8), options: .fragmentsAllowed) as? String
    }

    /// Claude Code moves into a worktree, or to another folder with cd, for its tools only: neither its process's folder
    /// nor its status file changes. Each entry of its transcript, projects/<folder it was started in>/<session>.jsonl,
    /// has the folder it was written in, so the last one is where it works now. Only what follows after (how much was
    /// read before) is read; its folder is nil when that part has none. How much is read now, up to its last whole line,
    /// or nil if it cannot be read.
    private static func lastFolder(in url: URL, after: UInt64) -> (folder: String?, size: UInt64)? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        // A transcript shorter than before was written again, so all of it is new.
        let from = after <= size ? after : 0
        var length = UInt64(transcriptTail.first)
        var read = from
        while from < size {
            let start = max(from, size > length ? size - length : 0)
            guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.read(upToCount: Int(size - start))
            else { return nil }
            // A line Claude Code is still writing is read again next time, whole, so its folder is not cut in two.
            read = data.lastIndex(of: UInt8(ascii: "\n")).map { start + UInt64($0 - data.startIndex) + 1 } ?? from
            let text = String(decoding: data, as: UTF8.self)
            if let folder = value(of: folderField, in: text, last: true) { return (folder, read) }
            guard start > from, length < UInt64(transcriptTail.most) else { break }
            length *= 2
        }
        return (nil, read)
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
