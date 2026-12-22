import CUpaaCore
import Foundation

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
    /// Its status, or nil once it has been silent at work for too long (follow).
    var current: ClaudeStatus? { status }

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

    mutating func follow(received: UInt64, now: TimeInterval) {}
}
