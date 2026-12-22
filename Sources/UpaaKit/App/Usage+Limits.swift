import Foundation

/// The limits in each tool's answer, a JSON value. nil is an answer that does not have them, as when the service changed.
extension Usage {
    static func claudeLimits(in answer: Any?) -> [Limit]? {
        guard let limits = (answer as? [String: Any])?["limits"] as? [[String: Any]] else { return nil }
        return limits.compactMap { limit -> Limit? in
            guard let percent = limit["percent"] as? Double else { return nil }
            let name: String
            switch limit["kind"] as? String {
            case "session": name = String(localized: "5h")
            case "weekly_all": name = String(localized: "Week")
            case "weekly_scoped":
                let model = ((limit["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
                name = String(localized: "Week (\(model ?? "?"))")
            default: return nil
            }
            return Limit(name: name, usedPercent: percent, resets: (limit["resets_at"] as? String).flatMap(date(iso:)))
        }
    }

    static func codexLimits(in answer: Any?) -> [Limit]? {
        guard let limits = ((answer as? [String: Any])?["result"] as? [String: Any])?["rateLimits"] as? [String: Any]
        else { return nil }
        var found: [Limit] = []
        if let month = limits["individualLimit"] as? [String: Any], let left = month["remainingPercent"] as? Double {
            found.append(Limit(name: String(localized: "Month"), usedPercent: whole - left,
                               resets: (month["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))))
        }
        // Some plans have a short window and a weekly one instead. The names are the app-server's (RateLimitWindow in
        // codex-rs/app-server-protocol, v2), and resetsAt is in seconds since 1970, as individualLimit's is.
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any], let used = window["usedPercent"] as? Double else { continue }
            let week = (window["windowDurationMins"] as? Double ?? 0) >= minutesInWeek
            found.append(Limit(name: week ? String(localized: "Week") : String(localized: "5h"), usedPercent: used,
                               resets: (window["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))))
        }
        return found
    }

    static func copilotLimits(in answer: Any?) -> [Limit]? {
        guard let body = answer as? [String: Any],
              let premium = (body["quota_snapshots"] as? [String: Any])?["premium_interactions"] as? [String: Any]
        else { return nil }
        guard (premium["unlimited"] as? Bool) != true, let left = premium["percent_remaining"] as? Double else { return [] }
        // The day alone, in UTC, whatever calendar the Mac uses.
        let day = ISO8601DateFormatter()
        day.formatOptions = .withFullDate
        return [Limit(name: String(localized: "Premium"), usedPercent: whole - left,
                      resets: (body["quota_reset_date"] as? String).flatMap(day.date(from:)))]
    }

    /// All of a quota, in percent. Codex and Copilot give what is left, which is turned into what is used.
    private static let whole: Double = 100

    /// A window this long or longer is a week's.
    private static let minutesInWeek: Double = 7 * 24 * 60

    /// An ISO 8601 time, with or without fractions of a second (Claude's have six digits, more than the formatter takes).
    private static func date(iso text: String) -> Date? {
        ISO8601DateFormatter().date(from: text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }
}
