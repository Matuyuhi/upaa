import Foundation

/// How the pull requests in the links panel stand (#490), read from GitHub with gh's login, by gh itself, so that upaa
/// never has the login's token. gh and Claude Code share the login's hourly limit of 5,000 points, so all of a window's
/// pull requests go in one question, which costs one point, and the last part of the limit is left to them.
struct PullRequestReads {
    /// What every window's panel last read, so that one pull request in two windows is asked about once.
    private(set) static var shared = PullRequestReads()
    private static var reading = false

    /// How often the pull requests shown are read, how long to wait after a read that failed (gh is missing or not
    /// signed in, or no network), and how old what was read may get and still show.
    private static let interval: TimeInterval = 30, retry: TimeInterval = 120, stale: TimeInterval = 300
    /// The most pull requests read, the newest links first. GitHub gives up on a question that takes it over 10 seconds.
    private static let most = 20
    /// The part of the hourly limit left to gh and Claude Code: with less than it left, nothing is read until the reset.
    private static let reserve = 0.2

    private var last: [PullRequest: (state: PullRequestState?, at: Date)] = [:]
    private var pausedUntil = Date.distantPast

    /// Reads how the pull requests shown stand in the background, when that is due, then calls done on the main thread.
    static func read(_ shown: [PullRequest], done: @escaping () -> Void) {
        guard !reading else { return }
        let asked = shared.due(shown, now: Date())
        guard !asked.isEmpty else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            // The host, as gh's own default may be a company's GitHub.
            let answer = Usage.run("gh", ["api", "graphql", "--hostname", "github.com", "-f", "query=" + question(asked)],
                                   from: Usage.toolPaths)
            DispatchQueue.main.async {
                shared.take(answer, to: asked, now: Date())
                reading = false
                done()
            }
        }
    }

    /// How a pull request stands, nil when that is not known. What was read too long ago may no longer hold, except that it
    /// is merged.
    func state(of pullRequest: PullRequest, now: Date) -> PullRequestState? {
        guard let (state, at) = last[pullRequest], now.timeIntervalSince(at) < Self.stale || state?.stage == .merged else { return nil }
        return state
    }

    /// The pull requests to ask about now: all of those shown that are not merged, once one of them is new or was read
    /// an interval ago.
    func due(_ shown: [PullRequest], now: Date) -> [PullRequest] {
        guard now >= pausedUntil else { return [] }
        let asked = shown.filter { last[$0]?.state?.stage != .merged }.prefix(Self.most)
        let due = asked.contains { last[$0].map { now.timeIntervalSince($0.at) >= Self.interval } ?? true }
        return due ? Array(asked) : []
    }

    /// Keeps the answer to the question about asked, nil when there was none.
    mutating func take(_ answer: String?, to asked: [PullRequest], now: Date) {
        let body = answer.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
        guard let data = body?["data"] as? [String: Any] else {
            pausedUntil = now + Self.retry
            return
        }
        for (index, pullRequest) in asked.enumerated() {
            // null for one the login cannot see.
            let found = (data[Self.name(index)] as? [String: Any])?["pullRequest"] as? [String: Any]
            last[pullRequest] = (found.flatMap(PullRequestState.init), now)
        }
        let limit = data["rateLimit"] as? [String: Any]
        if let all = limit?["limit"] as? Double, let left = limit?["remaining"] as? Double, left < all * Self.reserve {
            pausedUntil = (limit?["resetAt"] as? String).flatMap { try? Date($0, strategy: .iso8601) } ?? now + Self.retry
        }
    }

    /// What the answer about the pull request at index goes by.
    private static func name(_ index: Int) -> String { "p\(index)" }

    /// The question for GitHub's GraphQL API, each pull request on a line of its own.
    private static func question(_ asked: [PullRequest]) -> String {
        let each = asked.enumerated().map { index, asked in
            "\(name(index)): repository(owner: \"\(asked.owner)\", name: \"\(asked.repository)\") "
                + "{ pullRequest(number: \(asked.number)) { ...standing } }"
        }
        return """
        query {
        rateLimit { limit remaining resetAt }
        \(each.joined(separator: "\n"))
        }
        fragment standing on PullRequest {
          title state isDraft reviewDecision
          latestOpinionatedReviews(first: 20, writersOnly: true) { nodes { state } }
          reviewRequests { totalCount }
          commits(last: 1) { nodes { commit { statusCheckRollup { contexts(first: 100) {
            pageInfo { hasNextPage }
            nodes {
              ... on CheckRun { name conclusion startedAt detailsUrl checkSuite { workflowRun { event workflow { name } } } }
              ... on StatusContext { context state targetUrl }
            }
          } } } } }
        }
        """
    }
}
