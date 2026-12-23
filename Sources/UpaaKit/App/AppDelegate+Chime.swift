import AppKit

/// The mascots' hourly chime.
extension AppDelegate {
    /// A chime that fires later than this after its hour (the Mac slept through it) is left out.
    private static let chimeLateness: TimeInterval = 60

    /// Has the mascots tell the time at the next hour after `after`, and again at each hour after. After a chime it
    /// counts from that hour, so a clock set back a little does not bring the same hour again.
    func scheduleChime(after: Date = Date()) {
        guard let hour = Calendar.current.nextDate(after: max(after, Date()), matching: DateComponents(minute: 0, second: 0),
                                                   matchingPolicy: .nextTime) else { return }
        let timer = Timer(fire: hour, interval: 0, repeats: false) { [weak self] _ in
            self?.chime(at: hour)
            self?.scheduleChime(after: hour)
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Each window's mascot says the hour in a bubble, with how many tabs Claude waits in, in every window (#262).
    private func chime(at hour: Date) {
        guard config.mascot, config.mascotChime, Date().timeIntervalSince(hour) < Self.chimeLateness else { return }
        let time = Self.hourFormatter.string(from: hour)
        let waiting = windows.map(\.waitingTabs).reduce(0, +)
        let words = switch waiting {
        case 0: String(localized: "It's \(time).")
        case 1: String(localized: "It's \(time). Claude is waiting in a tab.")
        default: String(localized: "It's \(time). Claude is waiting in \(waiting) tabs.")
        }
        windows.forEach { $0.say(words) }
    }

    /// "3 PM", or "15時" in Japanese: the hour as the app's language says it.
    private static let hourFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        formatter.setLocalizedDateFormatFromTemplate("j")
        return formatter
    }()
}
