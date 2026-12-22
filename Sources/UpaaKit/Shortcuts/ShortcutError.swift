import AppIntents

/// Why an action did not run, as the Shortcuts app and Siri say it.
enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case notWaiting, closed, noFolder, notStarted, busy, denied

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notWaiting: "Claude is not waiting in any tab."
        case .closed: "The tab is closed."
        case .noFolder: "Could not find where the folder is."
        case .notStarted: "Could not start a shell."
        case .busy: "The window is already asking something. Answer it, then try again."
        case .denied: "The tab did not allow this."
        }
    }
}
