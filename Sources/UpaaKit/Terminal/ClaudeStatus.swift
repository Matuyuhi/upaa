import Foundation

/// What a Claude Code running in a pane is doing (#72), from the status file it keeps per process in its config folder,
/// sessions/<pid>.json. The program name does not tell Claude Code apart: it runs as a file named after its version.
/// Ordered by how much the user is wanted, so that a tab with two shows the one that wants more.
enum ClaudeStatus: Int, Comparable {
    /// Its turn is over.
    case idle
    case working
    /// It asks for a permission or an answer.
    case asking

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    /// ~/.claude/sessions, or under CLAUDE_CONFIG_DIR.
    private static let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
        ?? NSHomeDirectory() + "/.claude").appendingPathComponent("sessions")

    private struct File: Decodable {
        let status: String?
    }

    /// nil when the process with this ID is not Claude Code, or its file cannot be read.
    init?(pid: Int32) {
        guard let data = try? Data(contentsOf: Self.folder.appendingPathComponent("\(pid).json")),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        switch file.status {
        case "busy": self = .working
        case "waiting": self = .asking
        default: self = .idle
        }
    }
}
