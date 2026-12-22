import AppKit

/// The check for a newer version, and the update from its notice.
extension AppDelegate {
    /// The notice opens only from the toolbar's button, also after the check at launch: as a sheet, it would keep the
    /// terminal from the keyboard until it is answered (#187).
    func checkForUpdate() {
        UpdateCheck.start { [weak self] in self?.update = $0 }
    }

    /// Later, in the update notice: no window shows it again until the next launch.
    @objc func hideUpdate(_ sender: Any?) {
        update = nil
    }

    /// Update and Restart, in the update notice. It asks first, since the restart ends every pane's program, then
    /// installs the release and opens upaa again. A failed install says why and leaves upaa running as it was.
    @objc func installUpdate(_ sender: Any?) {
        guard let tag = update, !installingUpdate else { return }
        let running = windows.flatMap(\.running)
        let title = String(localized: "Update and Restart")
        let alert = TabbedWindow.alert(String(localized: "Update and restart upaa?"), button: title, running: running)
        if running.isEmpty {
            alert.informativeText = String(localized: "Every tab closes, and upaa opens again in the new version.")
        }
        guard alert.runModal() == .alertFirstButtonReturn, !installingUpdate else { return }
        installingUpdate = true
        let button = sender as? NSButton
        button?.isEnabled = false
        button?.title = String(localized: "Updating…")
        UpdateCheck.install(tag) { [weak self] failure in
            self?.installingUpdate = false
            guard let failure else {
                self?.restartingWith = Set(running)
                // The notice goes first: AppKit does not quit while a window has a sheet, and the notice is one. The new
                // version is installed, so it is not shown again if the quit is kept back either.
                self?.update = nil
                return NSApp.terminate(nil)
            }
            button?.isEnabled = true
            button?.title = title
            let alert = NSAlert()
            alert.messageText = String(localized: "The update failed")
            alert.informativeText = failure
            alert.runModal()
        }
    }
}
