import XCTest
@testable import UpaaKit

/// upaa read --last (#728): what the last command that ended in a pane printed, and only that, and only when its tab lets it go.
@MainActor
final class RemoteControlLastOutputTests: RemoteControlTestCase {
    /// More lines than the pane shows, and one more than go.
    private static let long = ReportedCommand.script(printing: "seq 201")
    private static let printed = "`zig build` (exit 1), last 200 of 201 lines:\n" + (2...201).map { "\($0)\n" }.joined()

    func testItPrintsTheEndOfTheOutputAlsoOutOfViewUnderTheCommandAndItsExitCode() throws {
        window = try WindowOfNumberedPanes(script: Self.long)
        try choose(.allow, tab: 0)
        let read = try upaa("read", "--last", "--pane", id(1))
        XCTAssertEqual(read.code, 0)
        XCTAssertEqual(read.text, Self.printed)
        // The screen's text, as before.
        XCTAssertTrue(try upaa("read", "--pane", id(1)).text.contains("$ ready"))
    }

    func testATabThatDeniesItGivesNothing() throws {
        window = try WindowOfNumberedPanes(script: Self.long)
        try choose(.deny, tab: 0)
        let read = try upaa("read", "--last", "--pane", id(1))
        XCTAssertEqual(read.code, 1)
        XCTAssertFalse(read.text.contains("zig build") || read.text.contains("201"), read.text)
        XCTAssertNil(window.window.attachedSheet)
    }

    func testATabThatAsksSaysWhichCommandAndHowMuchGoes() throws {
        window = try WindowOfNumberedPanes(script: Self.long)
        let denied = try start(["read", "--last", "--pane", id(1)])
        wait(for: "question") { window.window.attachedSheet != nil }
        let words = try XCTUnwrap(window.window.attachedSheet?.contentView).words.joined(separator: "\n")
        let size = [String(localized: "Lines: \(201)"), String(localized: "Only its end is read (lines: \(200))."),
                    String(localized: "That includes what is out of view.")]
        for part in ["`zig build` (exit 1)"] + size {
            XCTAssertTrue(words.contains(part), "\(part) is not in: \(words)")
        }
        try press("Deny")
        let answer = end(denied)
        XCTAssertEqual(answer.code, 1)
        XCTAssertFalse(answer.text.contains("201"), answer.text)
    }

    func testWhatWasAskedAboutGoesThoughThePaneWentOn() throws {
        window = try WindowOfNumberedPanes(script: Self.long)
        let read = try start(["read", "--last", "--pane", id(1)])
        wait(for: "question") { window.window.attachedSheet != nil }
        wait(for: "program") { window[1].session.foreground != nil }
        ReportedCommand.startNext(in: window[1])
        wait(for: "next command") { window[1].session.output == nil }
        try press("Allow")
        let answer = end(read)
        XCTAssertEqual(answer.code, 0)
        XCTAssertEqual(answer.text, Self.printed)
    }

    func testWithoutAnOutputItSaysWhyAndDoesNotAsk() throws {
        // At its prompt, a shell reads each key.
        let prompt = "stty -icanon; printf ready; "
        func report(_ report: String, _ rest: String) -> String { "printf '\\033]7385;\(report)=%s;\(rest)\\007' \"$UPAA_REPORT_KEY\"; " }
        let cases: [(name: String, script: String, isBusy: Bool)] = [
            ("a command that runs", report("run", "make") + "printf 'one\\nready'; ", true),
            // Whose shell has a key of its own, or none.
            ("a command that ended over ssh", report("run", "ssh host")
                + "printf '\\033]7385;run=other;ls\\007one\\n\\033]7385;end=other;0\\007ready'; ", true),
            ("a shell that does not report", "printf 'one\\n'; " + prompt, false),
            ("a shell where nothing has run", report("end", "0") + prompt, false),
            ("a command that printed nothing", report("run", "true") + report("end", "0") + prompt, false),
            ("a command that Ctrl-Z stopped", report("run", "make") + "printf 'one\\n'; " + report("end", "146") + prompt, false),
        ]
        for (name, script, isBusy) in cases {
            window = try WindowOfNumberedPanes(script: script + "read _")
            let read = try upaa("read", "--last", "--pane", id(1))
            XCTAssertEqual(read.code, 1, name)
            XCTAssertEqual(read.text.contains(String(localized: "The pane is still busy.")), isBusy, "\(name): \(read.text)")
            XCTAssertFalse(read.text.contains("one\n"), "\(name): \(read.text)")
            XCTAssertNil(window.window.attachedSheet, name)
        }
    }

    /// The command that asks is itself the one that runs there.
    func testAPaneDoesNotReadItsOwn() throws {
        window = try WindowOfNumberedPanes(script: #"""
            printf ready
            while read -r line; do
              printf '\033]7385;run=%s;%s\007' "$UPAA_REPORT_KEY" "$line"; eval "$line"
              printf '\033]7385;end=%s;0\007' "$UPAA_REPORT_KEY"
            done
            """#)
        try choose(.allow, tab: 0)
        window[1].session.write("echo one\n")
        wait(for: "output") { window[1].session.output != nil }
        XCTAssertEqual(try upaa("read", "--last", "--pane", id(1)).text, "`echo one` (exit 0):\none\n")
        window[1].session.write("'\(Self.command.path)' read --last --pane \(id(1)); echo \"code$?\"\n")
        wait(for: "answer") { window[1].session.plainText().contains("code1") }
    }

    func testItNeedsAPaneAndIsOnlyForRead() throws {
        window = try WindowOfNumberedPanes(script: Self.long)
        try choose(.allow, tab: 0)
        for arguments in [["read", "--last"], ["close", "--last", "--pane", id(1)], ["read", "--last", "--pane", id(1), "one"]] {
            XCTAssertEqual(end(try start(arguments)).code, Int32(RemoteControl.usageCode), "\(arguments)")
        }
        XCTAssertEqual(window.order, "1*")
    }
}
