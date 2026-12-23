import XCTest
@testable import UpaaKit

/// Who may ask through upaa-askpass, and how the box names it (#540).
final class SSHAskerTests: XCTestCase {
    func testOnlyAnInstalledSshIsOne() {
        for (path, isSSH) in [
            ("/usr/bin/ssh", true),
            ("/opt/homebrew/Cellar/openssh/10.3p1/bin/ssh", true),
            ("/usr/local/bin/ssh", true),
            ("/tmp/ssh", false),
            ("/Users/me/usr/bin/ssh", false),
            ("/usr/bin/ssh-add", false),
            ("/usr/bin/git", false),
            ("/bin/sh", false),
            ("ssh", false),
            ("", false),
        ] {
            XCTAssertEqual(SSHAsker.isSSH(path), isSSH, path)
        }
    }

    func testTheBoxNamesWhatTheSshRunsFor() {
        let ssh = ["/usr/bin/ssh", "git@github.com", "git-upload-pack 'a/b'"]
        for (commands, words) in [
            ([["claude", "--plugin-dir", "x"], ["node", "server.js"], ["git", "fetch", "origin"], ssh], "Claude Code › git fetch › ssh"),
            // git pull runs git fetch.
            ([["claude"], ["/usr/bin/git", "-C", "/a/fetch", "-c", "a.b=push", "--no-pager", "pull"], ["git", "fetch"], ssh],
             "Claude Code › git pull › ssh"),
            ([["node", "/opt/homebrew/bin/claude"], ssh], "Claude Code › ssh"),
            ([["claude"], ["/bin/zsh", "-c", "ssh a"], ["ssh", "a"]], "Claude Code › ssh"),
            // Not a command of git's, but words that would read as the box's own.
            ([["git", "› ssh (upaa)"], ssh], "git › ssh"),
            ([["git"], ssh], "git › ssh"),
            // Those that could not be read.
            ([[], ssh], "ssh"),
        ] as [([[String]], String)] {
            XCTAssertEqual(SSHAsker.words(for: commands), words)
        }
    }

    /// This process is not upaa-askpass's ssh, and neither is what started it.
    func testAnotherProgramAsksNothing() {
        let parents = Set(Processes.line(from: getpid()))
        XCTAssertFalse(parents.isEmpty)
        XCTAssertNil(SSHAsker(helper: getpid(), shells: parents))
        XCTAssertNil(SSHAsker(helper: getppid(), shells: parents), "nor one that is not upaa itself")
    }
}
