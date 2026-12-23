import XCTest
@testable import UpaaKit

/// Which of gh's logins the Copilot usage is read with.
final class UsageGitHubTokenTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-gh-\(UUID().uuidString)")

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// The token read with a stand-in gh signed in to these hosts, the first one its default. As gh does, it prints the
    /// token of the host asked for, and only an error without one.
    private func token(signedInTo hosts: [String]) throws -> String? {
        let gh = folder.appendingPathComponent("gh")
        try """
            #!/bin/sh
            [ "$1 $2" = "auth token" ] || exit 1
            [ "$3" = --hostname ] && host="$4" || host="\(hosts.first ?? "github.com")"
            for name in \(hosts.joined(separator: " ")); do
              [ "$name" = "$host" ] && echo "token-for-$name" && exit
            done
            echo "no oauth token found for $host" >&2
            exit 1
            """.write(to: gh, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gh.path)
        return Usage.gitHubToken(from: [folder.path])
    }

    func testItIsTheLoginForGitHubItself() throws {
        XCTAssertEqual(try token(signedInTo: ["github.com"]), "token-for-github.com")
        XCTAssertEqual(try token(signedInTo: ["git.example.com", "github.com"]), "token-for-github.com")
        XCTAssertNil(try token(signedInTo: ["git.example.com"]))
        XCTAssertNil(try token(signedInTo: []))
    }
}
