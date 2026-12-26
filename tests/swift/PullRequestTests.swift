import XCTest
@testable import UpaaKit

/// Which addresses in the links panel are pull requests.
final class PullRequestTests: XCTestCase {
    func testThePageOfAPullRequestOnGitHubIsOne() {
        let long = (owner: String(repeating: "o", count: 39), repository: String(repeating: "r", count: 100))
        let pages: [(String, String, String, Int32)] = [
            ("https://github.com/Matuyuhi/upaa/pull/70", "Matuyuhi", "upaa", 70),
            ("http://www.github.com/a/b/pull/1/", "a", "b", 1),
            ("HTTPS://GitHub.com/a_b/c.d-e_f/pull/1", "a_b", "c.d-e_f", 1),
            ("https://github.com/\(long.owner)/\(long.repository)/pull/2147483647", long.owner, long.repository, .max),
        ]
        for (address, owner, repository, number) in pages {
            let found = PullRequest(address)
            XCTAssertEqual(found?.owner, owner, address)
            XCTAssertEqual(found?.repository, repository, address)
            XCTAssertEqual(found?.number, number, address)
        }
    }

    func testItsRepositoryIsNamedOnlyAmongOthers() {
        for (addresses, names) in [
            (["a/upaa/pull/1", "A/Upaa/pull/2"], ["#1", "#2"]),
            (["a/upaa/pull/1", "a/docs/pull/1"], ["upaa#1", "docs#1"]),
            // A fork has the same name.
            (["a/upaa/pull/1", "b/Upaa/pull/1", "a/my-upaa/pull/1"], ["a/upaa#1", "b/Upaa#1", "my-upaa#1"]),
        ] {
            let pullRequests = addresses.compactMap { PullRequest("https://github.com/" + $0) }
            let repositories = Set(pullRequests.map(\.fullName))
            XCTAssertEqual(pullRequests.map { $0.name(among: repositories) }, names)
        }
    }

    func testNoOtherAddressIsOne() {
        for address in [
            "", "https://github.com", "https://github.com/a/b", "https://github.com/a/b/pull/", "https://github.com/a/b/pulls",
            "https://github.com/a/b/issues/1", "https://github.com/a/b/pull/x",
            // A place inside the page.
            "https://github.com/a/b/pull/1/files", "https://github.com/a/b/pull/1#issuecomment-2",
            // Other hosts, some made to look like GitHub.
            "https://github.com.example.com/a/b/pull/1", "https://github.com@example.com/a/b/pull/1", "https://gist.github.com/a/b/pull/1",
            "https://github.example.com/a/b/pull/1", "https://example.com/github.com/a/b/pull/1", "https://user@github.com/a/b/pull/1",
            "https://github.com:8443/a/b/pull/1", "ftp://github.com/a/b/pull/1",
            // What would end the name in a question to GitHub, or make the question too long, or a number GitHub does not take.
            "https://github.com/a%22/b/pull/1", "https://github.com/a/b\"){x}/pull/1", "https://github.com/a/b\\/pull/1",
            "https://github.com/\(String(repeating: "o", count: 40))/b/pull/1", "https://github.com/a/\(String(repeating: "r", count: 101))/pull/1",
            "https://github.com/a/b/pull/2147483648", "https://github.com/a/b/pull/-1",
        ] {
            XCTAssertNil(PullRequest(address), address)
        }
    }
}
