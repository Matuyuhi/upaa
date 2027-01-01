import Foundation

/// Where the user was told today that ssh logs in with an old key (#806), so that each destination is told of once a day. Kept
/// in the app's defaults, and only for the day.
struct WarnedHosts {
    private let defaults: UserDefaults
    private static let key = "ssh-key-warned"

    init(in defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func today(_ now: Date) -> [String: Date] {
        (defaults.dictionary(forKey: Self.key) as? [String: Date] ?? [:]).filter { Calendar.current.isDate($0.value, inSameDayAs: now) }
    }

    func contains(_ destination: String, now: Date) -> Bool { today(now)[destination] != nil }

    func add(_ destination: String, now: Date) {
        defaults.set(today(now).merging([destination: now]) { $1 }, forKey: Self.key)
    }
}
