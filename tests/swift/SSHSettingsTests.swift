import XCTest
@testable import UpaaKit

/// What is read of ssh -G (#806).
final class SSHSettingsTests: XCTestCase {
    private let host = "user me\nhostname prod.example.com\nport 22\n"

    private func settings(_ lines: String, agent: String = "/tmp/agent") -> SSHSettings? {
        SSHSettings(host + lines, shellsAgent: agent, folder: "/work")
    }

    func testTheDestinationIsWhereItConnectsTo() {
        XCTAssertEqual(settings("")?.destination, "me@prod.example.com:22")
    }

    func testTheFilesAreFoundFromTheFolderAndHome() {
        XCTAssertEqual(settings("identityfile ~/.ssh/id_ed25519\nidentityfile keys/a b\nidentityfile /etc/key\nidentityfile none\n")?.files,
                       [NSHomeDirectory() + "/.ssh/id_ed25519", "/work/keys/a b", "/etc/key"])
    }

    func testTheAgentIsTheSettingsOrElseTheShells() {
        for (lines, shells, agent) in [
            ("", "/tmp/agent", "/tmp/agent"),
            ("", "", nil),
            ("identityagent SSH_AUTH_SOCK\n", "/tmp/agent", "/tmp/agent"),
            ("identityagent none\n", "/tmp/agent", nil),
            ("identityagent ~/a b/agent.sock\n", "/tmp/agent", NSHomeDirectory() + "/a b/agent.sock"),
            // It only tries the keys of its files then, wherever they are.
            ("identitiesonly yes\n", "/tmp/agent", nil),
            ("identitiesonly no\n", "/tmp/agent", "/tmp/agent"),
        ] as [(String, String, String?)] {
            let settings = settings(lines, agent: shells)
            XCTAssertNotNil(settings, lines)
            XCTAssertEqual(settings?.agent, agent, lines)
        }
    }

    func testNothingIsSaidWhenTheKeysCannotBeTold() {
        for lines in ["pubkeyauthentication no\n", "pubkeyauthentication false\n", "certificatefile ~/.ssh/id-cert.pub\n",
                      "pkcs11provider /usr/lib/a.so\n", "identityfile ~/.ssh/%h\n", "identityfile ${KEYS}/a\n", "identityagent $AGENT\n"] {
            XCTAssertNil(settings(lines), lines)
        }
        for printed in ["", "user me\nhostname prod\n", "user me\nhostname\nport 22", "OpenSSH_10.3p1"] {
            XCTAssertNil(SSHSettings(printed, shellsAgent: "", folder: "/"), printed)
        }
        XCTAssertNotNil(settings("pubkeyauthentication true\npkcs11provider none\n"))
    }
}
