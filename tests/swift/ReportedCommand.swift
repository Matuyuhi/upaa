import Darwin
@testable import UpaaKit

/// A pane's program that stands for a shell with upaa's startup files: it reports a command, "zig build", that ended with exit
/// code 1, and the next one, "ls", which goes on, once startNext is called. Between them cat runs in the foreground, shows what
/// it gets, with an escape as ^[, and asks for pastes to be marked, as Claude Code does; with a status file for it
/// (ClaudeConfigFolder) it is one.
@MainActor
enum ReportedCommand {
    /// printing is what the command does, and thenPrinting the next one. With marksPastes false it does not ask for pastes to
    /// be marked.
    static func script(printing command: String, thenPrinting next: String = ":", marksPastes: Bool = true) -> String {
        """
        printf '\\033]7385;run=%s;zig build\\007' "$UPAA_REPORT_KEY"; \(command)
        printf '\\033]7385;end=%s;1\\007\\033[?2004\(marksPastes ? "h" : "l")$ ready\\n' "$UPAA_REPORT_KEY"
        stty -icanon -echo; set -m; cat -uv; printf '\\033]7385;run=%s;ls\\007' "$UPAA_REPORT_KEY"; \(next); read _
        """
    }

    static func startNext(in pane: TerminalView) {
        if let cat = pane.session.foreground { kill(cat, SIGTERM) }
    }
}
