import AppKit
import Carbon.HIToolbox

/// upaa > Secure Keyboard Entry (#268), as in Terminal.app: while it is on and upaa is the active app, other apps
/// cannot read the keys typed. Kept across launches.
final class SecureInput: NSObject, NSMenuItemValidation {
    static let shared = SecureInput()
    private static let key = "SecureKeyboardEntry"

    private var isOn = UserDefaults.standard.bool(forKey: SecureInput.key)
    /// Whether upaa has secure input on with the system now, so each enable is matched by one disable.
    private var enabled = false

    /// Follows upaa becoming and leaving the active app from launch.
    func start() {
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(update), name: name, object: nil)
        }
        update()
    }

    @objc func toggle(_ sender: Any?) {
        isOn.toggle()
        UserDefaults.standard.set(isOn, forKey: Self.key)
        update()
    }

    @objc private func update() {
        let wanted = isOn && NSApp.isActive
        guard wanted != enabled else { return }
        enabled = wanted
        _ = wanted ? EnableSecureEventInput() : DisableSecureEventInput()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.state = isOn ? .on : .off
        return true
    }
}
