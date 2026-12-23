/// What upaa knows of a newer version, for the notice in every window's toolbar and the app menu's Update and Restart.
struct UpdateState {
    /// The newer version's tag (UpdateCheck), nil with none. One found after Later has a notice again.
    var tag: String? {
        didSet { hidden = false }
    }
    /// The release is being installed; another press waits for it.
    var installing = false
    private var hidden = false
    private let canInstall: Bool

    /// canInstall says whether this copy can install a release (UpdateCheck.canInstall).
    init(canInstall: Bool) {
        self.canInstall = canInstall
    }

    /// The version that the notice tells of, until Later.
    var noticed: String? { hidden ? nil : tag }
    /// The version that Update and Restart installs: also after Later, which takes only the notice away.
    var installable: String? { canInstall && !installing ? tag : nil }

    /// Later, in the notice: it does not show again until the next launch or a newer version.
    mutating func hideNotice() {
        hidden = true
    }
}
