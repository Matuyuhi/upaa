import Foundation

/// What upaa new-tab and split start a new pane with (#405).
struct PaneStart {
    /// Its folder (--in). nil for the one of the pane it opens from.
    var folder: String?
    /// A command to run in its shell (--run).
    var run: String?
    /// Whether to start Claude Code in its shell (--claude).
    var claude = false

    /// The longest command to run, in bytes: less than the 1024 (MAX_CANON) that a terminal keeps of a line typed before
    /// the shell reads it.
    static let longestRun = 1000

    /// What to type into the shell, if anything.
    var line: String? { run ?? (claude ? ClaudeCode.command() : nil) }

    /// Why it cannot start, or nil. A shell that cannot enter its folder starts where upaa runs, and a command must not run
    /// there instead.
    var problem: String? {
        if let folder {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue,
                  FileManager.default.isExecutableFile(atPath: folder)
            else {
                return String(localized: "The folder \(folder) cannot be opened.")
            }
        }
        if let run, run.utf8.count > Self.longestRun {
            return String(localized: "The command is longer than \(Self.longestRun) bytes. Put it in a script.")
        }
        return nil
    }

    /// The pane whose tab says whether the command may run: the one it is asked from. An unknown process is asked about in
    /// the one that the new pane opens from.
    static func asked<Pane>(from caller: Pane?, opening pane: Pane) -> Pane {
        caller ?? pane
    }
}
