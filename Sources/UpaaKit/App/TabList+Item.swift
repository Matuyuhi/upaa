import Foundation

extension TabList {
    /// The second line is lead and then detail. When the row is too narrow, detail is shortened in the middle first,
    /// so what Claude Code is doing still shows beside a long folder (#235), and lead only in the narrowest list. dot is what the row's dot says to VoiceOver,
    /// nil without a dot; waiting makes it orange, for a Claude Code that waits for the user (#233), and bell, short of
    /// that, an orange bell, for a bell not seen yet (#270). colors are the name's color and the row's tint (#302).
    /// notice is a program's notification not seen yet, which takes the second line, as does ended, how a long command
    /// did, before it, and progress how far along a program in the tab says it is, a line along the row's bottom (#314).
    struct Item: Equatable {
        /// Tells the tab from the others as they change places.
        let id: UUID
        var title: String
        var lead: String
        var detail: String
        var dot: String?
        var waiting: Bool
        var bell: Bool
        var colors: TabColors
        var notice: String?
        var ended: CommandEnd?
        var progress: TerminalSession.Progress?
        /// It opens a Claude Code session from last time when its turn comes (#382): faded, with a spinner after
        /// its name.
        var opening = false
    }
}
