import Foundation

extension PaneEntity {
    /// The pane once its tab allows the action, asked in a sheet as for the upaa command until the tab is set otherwise.
    @MainActor
    func allowed(_ question: String, _ shown: String? = nil) async throws -> TerminalView {
        guard let found = self.pane else { throw ShortcutError.closed }
        let (window, pane) = found
        var detail = String(localized: "Pane \(String(pane.session.pid)) in “\(pane.session.title ?? "upaa")”.") + "\n"
            + String(localized: "Asked by the Shortcuts app or Siri.")
        if let shown { detail += "\n\n" + shown }
        // When the Shortcuts app or Siri gives up (its time is up, or the user stops it), the sheet goes, as for a command
        // that went away, so a later Allow types or reads for no one.
        let sheet = Sheet()
        let answer = await withTaskCancellationHandler {
            await withCheckedContinuation { (done: CheckedContinuation<Bool?, Never>) in
                sheet.withdraw = window.allow(pane, question, detail: detail) { done.resume(returning: $0) }
            }
        } onCancel: {
            Task { @MainActor in sheet.withdraw?() }
        }
        guard let answer else { throw ShortcutError.busy }
        guard answer else { throw ShortcutError.denied }
        guard window.contains(pane) else { throw ShortcutError.closed }
        return pane
    }

    /// What takes down the sheet that asks, while it shows.
    private final class Sheet: @unchecked Sendable {
        /// Used on the main thread only.
        var withdraw: (() -> Void)?
    }
}
