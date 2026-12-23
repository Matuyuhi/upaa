/// What the reviewers of a pull request said, or that it waits for them.
enum PullRequestReview {
    case waiting, approved, changesRequested

    /// From GitHub's answer about the pull request; nil when nobody was asked and nobody said anything. GitHub decides
    /// only where the repository asks for reviews. Elsewhere the last review of each person who can merge does.
    init?(_ pullRequest: [String: Any]) {
        let decision = pullRequest["reviewDecision"] as? String
        let reviews = (pullRequest["latestOpinionatedReviews"] as? [String: Any])?["nodes"] as? [Any] ?? []
        let said = decision.map { [$0] } ?? reviews.compactMap { ($0 as? [String: Any])?["state"] as? String }
        let asked = (pullRequest["reviewRequests"] as? [String: Any])?["totalCount"] as? Int ?? 0
        if said.contains("CHANGES_REQUESTED") {
            self = .changesRequested
        } else if said.contains("APPROVED") {
            self = .approved
        } else if said.contains("REVIEW_REQUIRED") || asked > 0 {
            self = .waiting
        } else {
            return nil
        }
    }
}
