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
    /// The pane that takes only letters now, and the input source that was on before, which macOS does not bring back.
    private var limited: TerminalView?
    private var sourceBefore: TISInputSource?

    /// Follows upaa becoming and leaving the active app from launch.
    func start() {
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(look), name: name, object: nil)
        }
        for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(unlimit), name: name, object: nil)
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
        let pane = NSApp.keyWindow?.firstResponder as? TerminalView
        let asked = automatic && NSApp.isActive && pane?.session.hidesInput == true
        limit(asked ? pane : nil)
        let wanted = asked || isOn && NSApp.isActive
        if wanted != enabled {
            enabled = wanted
            _ = wanted ? EnableSecureEventInput() : DisableSecureEventInput()
        }
        return asked
    }

    /// Has the pane take only letters, and the one before it anything again, with the input source that was on. As in
    /// macOS's own password fields, an input method would show the password while composing it. What it was composing before
    /// the question is dropped, as sudo and su drop what was typed before they ask.
    private func limit(_ pane: TerminalView?) {
        guard pane !== limited else { return }
        limited?.inputContext?.allowedInputSourceLocales = nil
        if let sourceBefore { TISSelectInputSource(sourceBefore) }
        sourceBefore = nil
        if let pane {
            sourceBefore = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
            pane.inputContext?.discardMarkedText()
            pane.unmarkText()
            pane.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        }
        limited = pane
    }

    /// Before upaa stops being the active app or quits, so that the input source comes back for upaa and not for the app
    /// after it, which has its own when macOS switches to a document's input source.
    @objc private func unlimit() {
        limit(nil)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.state = isOn ? .on : .off
        return true
    }
}
