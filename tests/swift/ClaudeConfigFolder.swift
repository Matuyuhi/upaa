import Foundation

/// The folder that stands for the user's ~/.claude in the tests. ClaudeCode reads CLAUDE_CONFIG_DIR once, so every test that
/// needs a Claude Code shares it, and empties it before it starts and after it ends.
enum ClaudeConfigFolder {
    static let url: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-claude-\(UUID().uuidString)")
        setenv("CLAUDE_CONFIG_DIR", url.path, 1)
        return url
    }()

    static func empty() throws {
        try remove()
        try FileManager.default.createDirectory(at: url.appendingPathComponent("sessions"), withIntermediateDirectories: true)
    }

    static func remove() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    /// Writes the status file that makes the process a Claude Code.
    static func write(_ json: String, for pid: Int32) throws {
        try json.write(to: url.appendingPathComponent("sessions/\(pid).json"), atomically: true, encoding: .utf8)
    }
}
