import Foundation

/// What upaa kept under its bundle identifier before com.matuyuhi.upaa (#242), copied once to the new one at launch:
/// its defaults (settings such as the tab bar's place, the Claude sessions to reopen, the update check and upaa's
/// language), its Caches folder (the closed tabs) and the windows macOS keeps to open again. The old ones are left as
/// they were. Called before anything reads the defaults or looks up text, since the language is one of them.
enum OldIdentifier {
    static let identifier = "local.upaa"
    /// Set in the old defaults once copied, so that the copy is made only once, even after the new defaults are
    /// deleted (scripts/measure.sh and the test workflow do that before each launch).
    private static let copiedKey = "UpaaCopiedToNewIdentifier"

    /// library is the user's Library folder.
    static func copy(from old: String, to new: String?, library: URL) {
        let defaults = UserDefaults.standard
        guard let new, new != old, let kept = defaults.persistentDomain(forName: old), kept[copiedKey] == nil else { return }
        // What the new identifier already has wins.
        let current = defaults.persistentDomain(forName: new) ?? [:]
        defaults.setPersistentDomain(kept.merging(current) { _, current in current }, forName: new)

        let manager = FileManager.default
        for (folder, suffix) in [("Caches", ""), ("Saved Application State", ".savedState")] {
            let folder = library.appendingPathComponent(folder)
            let to = folder.appendingPathComponent(new + suffix)
            if !manager.fileExists(atPath: to.path) {
                try? manager.copyItem(at: folder.appendingPathComponent(old + suffix), to: to)
            }
        }
        defaults.setPersistentDomain(kept.merging([copiedKey: true]) { _, marker in marker }, forName: old)
    }
}
