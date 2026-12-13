import AppKit
import UserNotifications

/// A program's notification as one of macOS's, while upaa is behind other apps (#314): the tab's name as its title and
/// the program's words under it. A click on it brings upaa forward and gives onOpen the pane it came from.
final class Notifications: NSObject, UNUserNotificationCenterDelegate {
    /// The pane's shell, as the upaa command names a pane (TerminalSession.pid). Called on the main thread.
    var onOpen: ((_ pane: Int32) -> Void)?
    /// Where a notification keeps its pane.
    private static let paneKey = "pane"
    /// macOS's notifications, from the first one posted. nil outside an .app (swift run), where the process has none.
    private lazy var center: UNUserNotificationCenter? = {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        return center
    }()

    /// macOS asks once whether upaa may notify, at the first one; refused, nothing is posted. A pane's newer
    /// notification takes the place of its older one.
    func post(title: String, body: String, pane: Int32) {
        guard let center else { return }
        center.requestAuthorization(options: [.alert]) { allowed, _ in
            guard allowed else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.userInfo = [Self.paneKey: Int(pane)]
            center.add(UNNotificationRequest(identifier: String(pane), content: content, trigger: nil)) { error in
                if let error { NSLog("upaa: cannot post a notification: %@", error.localizedDescription) }
            }
        }
    }

    /// Takes the ones posted out of Notification Center: upaa is in front again, where the tabs show them.
    func clear() {
        center?.removeAllDeliveredNotifications()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let pane = response.notification.request.content.userInfo[Self.paneKey] as? Int
        DispatchQueue.main.async { [weak self] in
            if let pane { self?.onOpen?(Int32(pane)) }
            done()
        }
    }
}
