import AppKit

/// The check for a newer version, and the update from its notice or the app menu.
extension AppDelegate {
    /// The notice opens only from the toolbar's button, also after the check at launch: as a sheet, it would keep the
    /// terminal from the keyboard until it is answered (#187).
    func checkForUpdate() {
        UpdateCheck.start { [weak self] in self?.update.tag = $0 }
    }

    /// Later, in the update notice: no window shows it again until the next launch. The app menu still installs it,
    /// which brings the toolbar's button back.
    @objc func hideUpdate(_ sender: Any?) {
        update.hideNotice()
    }

    /// Updating… in a window's footer, which is there after Later too: opens the notice there, and takes Later back.
    @objc func reopenUpdateNotice(_ sender: NSView) {
        update.showNotice()
        windows.first { $0.window === sender.window }?.showUpdate(sender)
    }

    /// Update and Restart, in the update notice and the app menu. It asks first, since the restart ends every pane's
    /// program, then installs the release and opens upaa again. A failed install says why and leaves upaa running as it
    /// was.
    @objc func installUpdate(_ sender: Any?) {
        guard let tag = update.installable else { return }
        let running = windows.flatMap(\.running)
        let alert = TabbedWindow.alert(
            String(localized: "Update and restart upaa?"), button: String(localized: "Update and Restart"), running: running)
        if running.isEmpty {
            alert.informativeText = String(localized: "Every tab closes, and upaa opens again in the new version.")
        }
        guard alert.runModal() == .alertFirstButtonReturn, !update.installing else { return }
        update.installing = true
        UpdateCheck.install(tag) { [weak self] failure in
            guard let failure else {
                self?.restartingWith = Set(running)
                // The new version is installed, so its notice is not shown again if the quit is kept back.
                self?.update = UpdateState(canInstall: UpdateCheck.canInstall)
                // AppKit does not quit while a window has a sheet or an alert is open, and one can be: the menu starts
                // this whatever the windows show. terminate returns only when the quit is kept back.
                let holding = NSApp.windows.filter(\.preventsApplicationTerminationWhenModal)
                for window in holding { window.preventsApplicationTerminationWhenModal = false }
                NSApp.terminate(nil)
                for window in holding { window.preventsApplicationTerminationWhenModal = true }
                return
            }
            self?.update.installing = false
            let alert = NSAlert()
            alert.messageText = String(localized: "The update failed")
            alert.informativeText = failure
            alert.runModal()
        }
    }
}
