import XCTest
@testable import UpaaKit

/// The box's words for what ssh asks (#540).
final class SSHQuestionTests: XCTestCase {
    func testAQuestionForAPasswordNamesWhatItIsFor() {
        for (words, title, placeholder) in [
            ("Enter passphrase for key '\(NSHomeDirectory())/.ssh/id_ed25519': ", "Key passphrase: ~/.ssh/id_ed25519", "Passphrase"),
            ("Enter passphrase for key '/keys/it's mine': ", "Key passphrase: /keys/it's mine", "Passphrase"),
            ("yuhi@example.com's password: ", "Password: yuhi@example.com", "Password"),
            // Asked by the server in words of its own, after the account, which ssh puts first.
            ("(yuhi@example.com) One-time code: ", "(yuhi@example.com) One-time code:", "Answer"),
            ("", "", "Answer"),
        ] {
            let question = SSHQuestion(words, hint: "")
            XCTAssertEqual(question.kind, .secret(placeholder: placeholder), words)
            XCTAssertEqual(question.title, title, words)
            XCTAssertEqual(question.lines, [], words)
        }
    }

    func testAHostSeenForTheFirstTimeShowsItsFingerprintWhole() {
        // As OpenSSH 10.3 and as earlier ones ask it.
        for (colon, end) in [(":", ""), ("", ".")] {
            let question = SSHQuestion("""
                The authenticity of host 'github.com (140.82.112.4)' can't be established.
                ED25519 key fingerprint is\(colon) SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU\(end)
                This key is not known by any other names\(end)
                Are you sure you want to continue connecting (yes/no/[fingerprint])? 
                """, hint: "")
            XCTAssertEqual(question.kind, .confirm(button: "Connect"))
            XCTAssertEqual(question.title, "First connection to github.com")
            XCTAssertEqual(question.lines, ["ED25519 fingerprint", "SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU"])
        }
    }

    func testWhatElseSshSaysOfAHostStays() {
        let question = SSHQuestion("""
            The authenticity of host '[127.0.0.1]:2222 ([127.0.0.1]:2222)' can't be established.
            RSA key fingerprint is: SHA256:abc
            This host key is known by the following other names/addresses:
                ~/.ssh/known_hosts:1: old.example.com
            Are you sure you want to continue connecting (yes/no/[fingerprint])? 
            """, hint: "")
        XCTAssertEqual(question.title, "First connection to [127.0.0.1]:2222")
        XCTAssertEqual(question.lines, ["RSA fingerprint", "SHA256:abc",
                                        "This host key is known by the following other names/addresses:",
                                        "~/.ssh/known_hosts:1: old.example.com"])
    }

    func testAYesOrNoInOtherWordsShowsThemAll() {
        let question = SSHQuestion("The host key changed.\nGo on (yes/no)? ", hint: "")
        XCTAssertEqual(question.kind, .confirm(button: "Connect"))
        XCTAssertEqual([question.title] + question.lines, ["The host key changed.", "Go on (yes/no)?"])
    }

    /// ssh says of what kind these are, so that no field for a password shows for them.
    func testAHintTellsWhatTakesNoPassword() {
        let asks = SSHQuestion("Allow shared connection to example.com?", hint: "confirm")
        XCTAssertEqual(asks.kind, .confirm(button: "Allow"))
        XCTAssertEqual(asks.title, "Allow shared connection to example.com?")
        let tells = SSHQuestion("Confirm user presence for key ED25519-SK SHA256:abc", hint: "none")
        XCTAssertEqual(tells.kind, .notice)
        XCTAssertEqual(tells.title, "Confirm user presence for key ED25519-SK SHA256:abc")
    }

    /// A server picks the words of some questions, so none may turn the line around or hide a part of it.
    func testWhatDoesNotShowIsWrittenOut() {
        let question = SSHQuestion("(a@b) \u{202e}drow\u{1b}[8mssap: ", hint: "")
        XCTAssertEqual(question.title, "(a@b) <U+202E>drow^[[8mssap:")
    }
}
