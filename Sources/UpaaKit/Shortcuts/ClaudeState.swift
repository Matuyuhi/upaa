import AppIntents

/// What a pane's Claude Code is doing, for the Shortcuts app, and by its raw value in the last column of upaa list.
enum ClaudeState: String, AppEnum, CaseIterable {
    case idle, working, asking

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Claude Code"
    static var caseDisplayRepresentations: [ClaudeState: DisplayRepresentation] = [
        .idle: "Idle",
        .working: "Working",
        .asking: "Waiting",
    ]

    init(_ status: ClaudeStatus) {
        switch status {
        case .idle: self = .idle
        case .working: self = .working
        case .asking: self = .asking
        }
    }
}
