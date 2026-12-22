import AppKit
import Carbon.HIToolbox

/// upaa > Secure Keyboard Entry (#268), as in Terminal.app: while it is on and upaa is the active app, other apps
/// cannot read the keys typed. Kept across launches. Turned off there, it is still on while the pane typed into asks for
/// a password (#374).
final class SecureInput: NSObject, NSMenuItemValidation {
    static let shared = SecureInput()
    private static let key = "SecureKeyboardEntry"
    /// How long after the pane's output it is looked at again, and how often while it asks for a password.
    private static let lookInterval: TimeInterval = 0.2

    /// Whether a password asked for turns it on (macos-auto-secure-input).
    var automatic = false {
        didSet { look() }
    }
    private var isOn = UserDefaults.standard.bool(forKey: SecureInput.key)
    /// Whether upaa has secure input on with the system now, so each enable is matched by one disable.
    private var enabled = false
    private var timer: Timer?

    /// Follows upaa becoming and leaving the active app from launch.
    func start() {
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(look), name: name, object: nil)
        }
        look()
    }

    @objc func toggle(_ sender: Any?) {
        isOn.toggle()
        UserDefaults.standard.set(isOn, forKey: Self.key)
        look()
    }

    /// Called when the pane with the keyboard has output, and when a pane takes or loses the keyboard. A program can hide
    /// the typing just after it writes its question, and shows it again without writing anything, so the pane is looked
    /// at once more later, and then for as long as it asks for a password. Nothing runs while no pane does.
    @objc func look() {
        update()
        timer?.invalidate()
        guard automatic, NSApp.isActive else { return }
        let timer = Timer(timeInterval: Self.lookInterval, repeats: true) { [weak self] timer in
            if self?.update() != true { timer.invalidate() }
        }
        // Also while a menu or an alert is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Turns secure input on or off with the system by what holds now. Returns whether a password is asked for.
    @discardableResult
    private func update() -> Bool {
        let asked = automatic && NSApp.isActive
            && (NSApp.keyWindow?.firstResponder as? TerminalView)?.session.hidesInput == true
        let wanted = asked || isOn && NSApp.isActive
        if wanted != enabled {
            enabled = wanted
            _ = wanted ? EnableSecureEventInput() : DisableSecureEventInput()
        }
        return asked
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.state = isOn ? .on : .off
        return true
    }
}
