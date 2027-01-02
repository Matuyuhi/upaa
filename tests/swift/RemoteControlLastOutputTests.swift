import XCTest
@testable import UpaaKit

/// upaa read --last (#728): what the last command in a pane printed, or has printed so far (#809), and only that, and only when
/// its tab lets it go.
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
            ("a command that has printed nothing yet", "printf ready; " + report("run", "make"), true),
            ("a full-screen program", report("run", "vim") + "printf 'one\\n\\033[?1049hready'; ", true),
            ("a shell that does not report", "printf 'one\\n'; " + prompt, false),
            ("a shell where nothing has run", report("end", "0") + prompt, false),
            ("a command that printed nothing", report("run", "true") + report("end", "0") + prompt, false),
            ("a command that Ctrl-Z stopped", report("run", "make") + "printf 'one\\n'; " + report("end", "146") + prompt, false),
        ]
        for (name, script, isBusy) in cases {
            window = try WindowOfNumberedPanes(script: script + "read _")
            let read = try upaa("read", "--last", "--pane", id(1))
            XCTAssertEqual(read.code, 1, name)
            XCTAssertEqual(read.text.contains(Self.busy), isBusy, "\(name): \(read.text)")
            XCTAssertFalse(read.text.contains("one\n"), "\(name): \(read.text)")
            XCTAssertNil(window.window.attachedSheet, name)
        }
    }

    private static let busy = String(localized: "The pane is still busy, with no output to read: nothing was printed yet, a full-screen program or a Claude Code runs, or the shell does not report its commands (zsh and fish do).")

    func testOfACommandThatRunsItPrintsWhatCameSoFarAndThatItRuns() throws {
        let run = #"printf '\033]7385;run=%s;%s\007' "$UPAA_REPORT_KEY" "#
        let cases = [
            (script: run + "make; printf 'one\\nready'; ", text: "`make` (still running):\none\nready\n"),
            // Over ssh, whose shell has a key of its own, or none: all of the session.
            (run + "'ssh host'; printf '$ ls\\n\\033]7385;run=other;ls\\007one\\n\\033]7385;end=other;0\\007ready'; ",
             "`ssh host` (still running):\n$ ls\none\nready\n"),
            (run + "make; seq 201; printf ready; ", "`make` (still running), last 200 of 202 lines:\n"
                + (3...201).map { "\($0)\n" }.joined() + "ready\n"),
        ]
        for (script, text) in cases {
            window = try WindowOfNumberedPanes(script: script + "read _")
            try choose(.allow, tab: 0)
            let read = try upaa("read", "--last", "--pane", id(1))
            XCTAssertEqual(read.code, 0, text)
            XCTAssertEqual(read.text, text)
        }
    }

    /// Its conversation is what the command that runs there has printed. Also with claude = false, where its tab does not show it.
    func testItGivesNothingOfAClaudeCodeThatRuns() throws {
        try ClaudeConfigFolder.empty()
        defer { try? ClaudeConfigFolder.remove() }
        for config in ["", "claude = false"] {
            window = try WindowOfNumberedPanes(config: config,
                                               script: ReportedCommand.script(printing: "echo ended", thenPrinting: "echo conversation; cat"))
            try choose(.allow, tab: 0)
            let pane = window[1]
            wait(for: "program") { pane.session.foreground != nil }
            ReportedCommand.startNext(in: pane)
            wait(for: "conversation") { pane.output.soFar != nil && pane.session.foreground != nil }
            XCTAssertTrue(try upaa("read", "--last", "--pane", id(1)).text.contains("conversation"), "before it is one")
            try ClaudeConfigFolder.write(#"{"status":"idle"}"#, for: XCTUnwrap(pane.session.foreground))
            let read = try upaa("read", "--last", "--pane", id(1))
            XCTAssertEqual(read.code, 1, config)
            XCTAssertTrue(read.text.contains(Self.busy), read.text)
            XCTAssertFalse(read.text.contains("conversation"), read.text)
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
