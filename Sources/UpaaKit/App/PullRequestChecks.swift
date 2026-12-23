import Foundation

/// How the CI of a pull request's last commit went.
enum PullRequestChecks: Equatable {
    case passed
    case running(done: Int, all: Int)
    /// The checks that failed, and the web page of the first that has one.
    case failed(names: [String], page: String?)

    /// What GitHub calls a check that is over and holds nothing up, and one that is not over.
    private static let passing: Set = ["SUCCESS", "NEUTRAL", "SKIPPED"], unfinished: Set = ["PENDING", "EXPECTED"]

    /// From GitHub's list of the commit's checks: check runs (GitHub Actions, and other apps) and statuses, the older
    /// way. nil without any, and when the list was cut and none in it failed, as one after it may have.
    init?(_ contexts: [String: Any]) {
        // A check that ran again is listed for each time, and the last counts, as gh pr checks has it.
        var names: [[String]] = []
        var last: [[String]: [String: Any]] = [:]
        for case let check as [String: Any] in contexts["nodes"] as? [Any] ?? [] {
            guard let name = (check["name"] ?? check["context"]) as? String else { continue }
            let run = (check["checkSuite"] as? [String: Any])?["workflowRun"] as? [String: Any]
            let key = [name, (run?["workflow"] as? [String: Any])?["name"] as? String ?? "", run?["event"] as? String ?? ""]
            if let other = last[key], Self.started(other) > Self.started(check) { continue }
            if last[key] == nil { names.append(key) }
            last[key] = check
        }
        let results = names.map { (name: $0[0], check: last[$0]!, result: Self.result(last[$0]!)) }
        let failed = results.filter { !Self.passing.contains($0.result) && !Self.unfinished.contains($0.result) }
        let running = results.filter { Self.unfinished.contains($0.result) }.count
        if !failed.isEmpty {
            self = .failed(names: failed.map { $0.name.plainLine }, page: failed.lazy.compactMap { Self.page($0.check) }.first)
        } else if results.isEmpty || (contexts["pageInfo"] as? [String: Any])?["hasNextPage"] as? Bool == true {
            return nil
        } else {
            self = running == 0 ? .passed : .running(done: results.count - running, all: results.count)
        }
    }

    /// When a check started, as text that sorts by time; one still to start comes after every time.
    private static func started(_ check: [String: Any]) -> String { check["startedAt"] as? String ?? "~" }

    /// A status has a state. A check run has a conclusion once it is over.
    private static func result(_ check: [String: Any]) -> String {
        check["state"] as? String ?? check["conclusion"] as? String ?? "PENDING"
    }

    /// The page a check gives for its details. Whatever ran the check wrote the address, so only a web page counts.
    private static func page(_ check: [String: Any]) -> String? {
        guard let address = (check["detailsUrl"] ?? check["targetUrl"]) as? String,
              ["https", "http"].contains(URL(string: address)?.scheme?.lowercased()) else { return nil }
        return address
    }
}
