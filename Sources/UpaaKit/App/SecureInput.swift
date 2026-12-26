import AppKit
import Carbon.HIToolbox

/// upaa > Secure Keyboard Entry (#268), as in Terminal.app: while it is on and upaa is the active app, other apps
/// cannot read the keys typed. Kept across launches. Turned off there, it is still on while the pane typed into asks for
/// a password (#374), and that pane then takes only letters (#394).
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
    /// The pane with the keyboard, while it takes only letters.
    private var limited: TerminalView?

    /// Follows upaa becoming and leaving the active app from launch.
    func start() {
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(lookSoon), name: name, object: nil)
        }
        for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(leave), name: name, object: nil)
        }
        look()
    }

    @objc func toggle(_ sender: Any?) {
        isOn.toggle()
        UserDefaults.standard.set(isOn, forKey: Self.key)
        look()
    }

    /// Called when a pane takes or loses the keyboard. Only after that does the window name the pane its first responder,
    /// and macOS put on the input source that a pane has of its own.
    @objc func lookSoon() {
        DispatchQueue.main.async { self.look() }
    }

    /// Called when the pane with the keyboard has output, and through lookSoon. A program can hide the typing just after it
    /// writes its question, and shows it again without writing anything, so the pane is looked at once more later, and then
    /// for as long as it asks for a password. Nothing runs while no pane does.
    func look() {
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
        let pane = NSApp.isActive ? NSApp.keyWindow?.firstResponder as? TerminalView : nil
        let asked = automatic && pane?.session.hidesInput == true
        if limited !== pane { leave() }
        if let pane { limit(pane, asked) }
        limited = asked ? pane : nil
        let wanted = asked || isOn && NSApp.isActive
        if wanted != enabled {
            enabled = wanted
            _ = wanted ? EnableSecureEventInput() : DisableSecureEventInput()
        }
        return asked
    }

    /// Has the pane take only letters while it asks, and then anything again, with the input source that was on, which
    /// macOS does not bring back. As in macOS's own password fields, an input method would show the password while
    /// composing it. What it was composing before the question is dropped, as sudo and su drop what was typed before.
    private func limit(_ pane: TerminalView, _ asked: Bool) {
        guard asked != (pane.sourceBefore != nil) else { return }
        if asked {
            pane.sourceBefore = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
            pane.inputContext?.discardMarkedText()
            pane.unmarkText()
            pane.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        } else {
            pane.inputContext?.allowedInputSourceLocales = nil
            TISSelectInputSource(pane.sourceBefore)
            pane.sourceBefore = nil
        }
    }

    /// The keyboard goes from the pane that asks to another pane or app, or upaa quits, so the input source that was on
    /// comes back. Not when macOS keeps one for each document, since that would change the one of what the keyboard goes to
    /// (#558): the pane stays limited, and gets its source back once it has the keyboard and no longer asks.
    @objc private func leave() {
        if let limited, !Self.sourcePerDocument { limit(limited, false) }
        limited = nil
    }

    /// System Settings > Keyboard > Input Sources > Automatically switch to a document's input source. Not there until it
    /// is turned on once.
    private static var sourcePerDocument: Bool {
        let settings = UserDefaults(suiteName: "com.apple.HIToolbox")?.dictionary(forKey: "AppleGlobalTextInputProperties")
        return settings?["TextInputGlobalPropertyPerContextInput"] as? Bool ?? false
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.state = isOn ? .on : .off
        return true
    }
}
