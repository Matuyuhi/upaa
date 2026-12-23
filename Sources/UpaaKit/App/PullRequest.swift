import Foundation

/// A pull request on github.com, by the address of its page. An address inside that page (a comment, the changed files)
/// is not taken for one, as it leads to a place of its own.
struct PullRequest: Hashable {
    let owner: String
    let repository: String
    /// As wide as GitHub's API takes it.
    let number: Int32

    /// Names as GitHub lets them be, so that they go into a question to it as they are (PullRequestReads).
    private static let page = try! NSRegularExpression(
        pattern: "^https?://(?:www\\.)?github\\.com/([A-Za-z0-9_-]{1,39})/([A-Za-z0-9._-]{1,100})/pull/([0-9]+)/?$",
        options: .caseInsensitive)

    /// nil when address is no pull request's page.
    init?(_ address: String) {
        guard let match = Self.page.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)) else { return nil }
        let parts = (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: address).map { String(address[$0]) } }
        guard parts.count == 3, let number = Int32(parts[2]) else { return nil }
        (owner, repository, self.number) = (parts[0], parts[1], number)
    }
}
