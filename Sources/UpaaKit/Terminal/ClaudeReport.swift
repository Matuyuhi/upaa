import CUpaaCore
import Foundation

/// What Claude Code says it is doing (OSC 7501, #350), as soon as it says, also on the far side of ssh: its status, and
/// while it asks, what for and its one line about it.
struct ClaudeReport {
    /// What it asks the user for; unsaid when it did not say.
    enum Need {
        case unsaid, permission, answer, login
        /// Not Claude Code itself but an ssh that it runs (#540).
        case ssh

        /// In short, for beside its line.
        var words: String {
            switch self {
            case .permission: String(localized: "Waiting for permission")
            case .answer: String(localized: "Question")
            case .login: String(localized: "Waiting for login")
            case .ssh: String(localized: "Question from ssh")
            case .unsaid: String(localized: "Waiting")
            }
        }
    }

    let status: ClaudeStatus
    let need: Need
    /// Its line, such as the command it asks to run; "" without one, and while it does not ask.
    let message: String
    /// Its status, or nil once it has been silent at work for too long (follow).
    var current: ClaudeStatus? { isLost ? nil : status }
    private var isLost = false
    /// How many bytes its pane had received when last followed with more than before, and when that was.
    private var heard: (bytes: UInt64, at: TimeInterval)?

    /// How long one at work may send nothing before it counts as gone. At work it draws again and again, with at most 10
    /// seconds in between as measured for #410; only its transcript (Ctrl-O) and screen reader mode are silent for longer.
    private static let longestSilence: TimeInterval = 5 * 60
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

    /// For a pane where ssh asks this question, which waits for the user as Claude Code does.
    init(question: String) {
        status = .asking
        need = .ssh
        message = question
    }

    /// Follows how many bytes its pane has received by now, a time in seconds that only goes on while the Mac is awake.
    /// On the far side of ssh, one that was killed or cut off does not say that it ended, so its silence stands for that
    /// (#410). One that waits for the user or whose turn is over is silent anyway. Its next report is a new ClaudeReport.
    mutating func follow(received: UInt64, now: TimeInterval) {
        guard status == .working, !isLost else { return }
        if let heard, heard.bytes == received {
            isLost = now - heard.at >= Self.longestSilence
        } else {
            heard = (received, now)
        }
    }
}
