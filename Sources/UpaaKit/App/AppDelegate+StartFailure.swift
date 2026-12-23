import AppKit

extension AppDelegate {
    /// Says on a sheet of the window why a pane could not open (#586), or on an alert with no window, as at launch, or with
    /// one in the Dock. Only on one at a time: with Cmd-T held down, or several folders opened together, one would come
    /// after another.
    func say(_ title: String, because error: Error, on window: NSWindow?) {
        guard startFailure == nil else { return NSSound.beep() }
        let alert = NSAlert()
        startFailure = alert
        alert.messageText = title
        alert.informativeText = Self.reason(for: error, in: windows)
        if let window, !window.isMiniaturized { return alert.beginSheetModal(for: window) }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// Why a pane could not open, with upaa's windows.
    static func reason(for error: Error, in windows: [TabbedWindow]) -> String {
        (error as? StartFailure ?? .other).reason(own: windows.reduce(0) { $0 + $1.panes.count }, most: StartFailure.mostTerminals)
    }
}
