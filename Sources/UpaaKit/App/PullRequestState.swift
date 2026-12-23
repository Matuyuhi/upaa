/// How a pull request stands, as the links panel's row says it.
struct PullRequestState: Equatable {
    let title: String
    let stage: PullRequestStage
    let isDraft: Bool
    /// Its CI and its reviews, nil without any and once it is merged or closed. A draft does not ask for reviews yet.
    let checks: PullRequestChecks?
    let review: PullRequestReview?

    /// From GitHub's answer about the pull request (PullRequestReads.question).
    init?(_ answer: [String: Any]) {
        guard let title = answer["title"] as? String,
              let stage = (answer["state"] as? String).flatMap(PullRequestStage.init) else { return nil }
        self.title = title.plainLine
        self.stage = stage
        isDraft = stage == .open && answer["isDraft"] as? Bool == true
        let commit = ((answer["commits"] as? [String: Any])?["nodes"] as? [Any])?.last as? [String: Any]
        let rollup = (commit?["commit"] as? [String: Any])?["statusCheckRollup"] as? [String: Any]
        checks = stage == .open ? (rollup?["contexts"] as? [String: Any]).flatMap(PullRequestChecks.init) : nil
        review = stage == .open && !isDraft ? PullRequestReview(answer) : nil
    }
}
