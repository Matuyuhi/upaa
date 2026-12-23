import Foundation

/// What upaa knows of a newer version, for the notice in every window's toolbar and the app menu's Update and Restart.
struct UpdateState {
    /// The newer version's tag (UpdateCheck), nil with none. One found after Later has a notice again.
    var tag: String? {
        didSet { if tag != oldValue { hidden = false } }
    }
    /// The release is being installed; another press waits for it. One started from the app menu after Later has the
    /// notice again, which says so, and keeps it if the install fails, as one started from the notice does.
    var installing = false {
        didSet { if installing { showNotice() } }
    }
    /// The version that was installed while this one runs on: the restart after it was kept back, or `upaa update` in a
    /// terminal installed it.
    var installed: String?
    private var hidden = false
    /// Whether this copy can install a release (UpdateCheck.canInstall).
    let canInstall: Bool

    init(canInstall: Bool) {
        self.canInstall = canInstall
    }

    /// The version that the notice tells of, until Later.
    var noticed: String? { hidden ? nil : tag }
    /// The version that Update and Restart installs: also after Later, which takes only the notice away.
    var installable: String? { canInstall && !installing ? tag : nil }

    /// Whether the version is installed, so that only the restart is left. A newer one found since is not.
    var needsOnlyRestart: Bool { restartTitle != nil }
    /// What the notice and About upaa (#612) say then.
    var restartTitle: String? {
        guard !installing, let tag, tag == installed else { return nil }
        let version = String(tag.trimmingPrefix("v"))
        return String(localized: "Restart to use \(version)")
    }

    /// Later, in the notice: it does not show again until the next launch, a newer version or an install.
    mutating func hideNotice() {
        hidden = true
    }

    /// What InstalledVersion says. A version installed in a terminal has a notice, also after Later, as one installed
    /// from the app menu does, and also when the check has not found it yet. One older than what the check found has none.
    mutating func found(installed version: String?) {
        guard version != installed else { return }
        installed = version
        guard let version, !installing else { return }
        if tag.map({ version.compare($0, options: .numeric) == .orderedDescending }) ?? true { tag = version }
        if tag == version { showNotice() }
    }

    /// The check is turned off: no window tells of a version any more, but for one that is being installed.
    mutating func forget() {
        guard !installing else { return }
        tag = nil
        installed = nil
    }

    /// Takes back Later.
    mutating func showNotice() {
        hidden = false
    }
}
