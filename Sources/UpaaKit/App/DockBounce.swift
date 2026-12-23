/// When the Dock's icon bounces: while upaa is not the active app, for the first call since it last was (#270), and for each
/// question of an ssh's (#582).
struct DockBounce {
    private var bounced = false

    /// Whether the icon bounces for the call.
    mutating func bounces(for call: DockCall, active: Bool) -> Bool {
        guard !active, !bounced || call == .question else { return false }
        bounced = true
        return true
    }

    /// upaa became the active app.
    mutating func seen() {
        bounced = false
    }
}
