import XCTest
@testable import UpaaKit

/// What was said in a transcript's line. The lines are as Claude Code 2.1.358 writes them, with the fields that nothing reads
/// left out, but for those marked older.
final class ConversationLineTests: XCTestCase {
    private func texts(_ line: String) -> [String] {
        Array(line.utf8).withUnsafeBytes { ConversationLine.texts(in: $0, with: SearchWords("")) }
    }

    private func user(_ content: String, _ fields: String = #""origin":{"kind":"human"}"#) -> String {
        #"{"parentUuid":null,"isSidechain":false,"type":"user","message":{"role":"user","content":\#(content)},\#(fields)}"#
    }

    func testWhatTheUserAndClaudeSaidIsRead() {
        for (line, said) in [
            (user(#""カーソルの \"点滅\"\n止まらない""#), ["カーソルの \"点滅\"\n止まらない"]),
            // Older: without who it is from.
            (user(#""fix it""#, #""userType":"external""#), ["fix it"]),
            (user(#"[{"type":"image","source":{"type":"base64","data":"aGk="}},{"type":"text","text":"this one"}]"#), ["this one"]),
            (#"{"message":{"type":"message","role":"assistant","content":[{"type":"text","text":"Done."}]},"type":"assistant"}"#, ["Done."]),
            // Sent while Claude was at work.
            (#"{"attachment":{"type":"queued_command","prompt":"and the docs","commandMode":"prompt","origin":{"kind":"human"}},"type":"attachment"}"#,
             ["and the docs"]),
            (user(#""what is \"type\":\"system\" in {\"attachment\":{\"type\":\"file\"}}?""#),
             [#"what is "type":"system" in {"attachment":{"type":"file"}}?"#]),
            // An attachment's type after another field.
            (#"{"attachment":{"prompt":"later","type":"queued_command"},"type":"attachment"}"#, ["later"]),
        ] {
            XCTAssertEqual(texts(line), said, line)
        }
    }

    func testWhatToolsGaveAndClaudeCodePutInIsNot() {
        for line in [
            user(#"[{"tool_use_id":"a","type":"tool_result","content":"secret of a file"}]"#),
            user(#"[{"tool_use_id":"a","type":"tool_result","content":[{"type":"text","text":"secret of a file"}]}]"#),
            #"{"message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"cat a"}}]},"type":"assistant"}"#,
            #"{"message":{"role":"assistant","content":[{"type":"thinking","thinking":"hm"}]},"type":"assistant"}"#,
            #"{"message":{"role":"assistant","content":[{"type":"text","text":"API Error"}]},"type":"assistant","isApiErrorMessage":true}"#,
            user(#""<bash-input>ls</bash-input>""#, #""rowSource":"local""#),
            user(#""<bash-stdout>a </bash-stdout> b</bash-stdout><bash-stderr></bash-stderr>""#, #""rowSource":"local""#),
            user(#""<local-command-stdout>Compacted</local-command-stdout>""#, #""rowSource":"local""#),
            user(#""[Request interrupted by user]""#),
            user(#""the body of a skill""#, #""isMeta":true"#),
            user(#""This session is being continued""#, #""isCompactSummary":true"#),
            user(#""a task ended""#, #""origin":{"kind":"task-notification"}"#),
            #"{"isSidechain":true,"type":"user","message":{"role":"user","content":"look for it"}}"#,
            #"{"attachment":{"type":"queued_command","prompt":"a task ended","commandMode":"task-notification"},"type":"attachment"}"#,
            #"{"type":"api-request-blob","message":{"role":"user","content":[{"type":"text","text":"a note"}]}}"#,
            #"{"parentUuid":"a","type":"progress","data":{"message":{"type":"user","message":{"content":[{"type":"text","text":"a"}]}}}}"#,
            #"{"attachment":{"type":"file","content":{"type":"user"}},"type":"attachment"}"#,
            #"{"type":"last-prompt","lastPrompt":"fix it"}"#,
        ] {
            XCTAssertEqual(texts(line), [], line)
        }
    }

    func testOnlyTextsWithEveryWordAreGiven() {
        let line = user(##"[{"type":"text","text":"A cursor"},{"type":"text","text":"it blinks"},{"type":"text","text":"cursor\n\u0062links"}]"##)
        for (words, said) in [("cursor", ["A cursor", "cursor\nblinks"]), ("Blinks CURSOR", ["cursor\nblinks"]), ("text", [])] {
            XCTAssertEqual(Array(line.utf8).withUnsafeBytes { ConversationLine.texts(in: $0, with: SearchWords(words)) }, said, words)
        }
    }

    func testWhatClaudeCodePutsIntoAMessageIsTakenOut() {
        for (message, said) in [
            ("<command-message>mine</command-message>\\n<command-name>/mine</command-name>\\n<command-args>the docs</command-args>", "\n\nthe docs"),
            ("<ide_selection>let a = 1</ide_selection>why?", "why?"),
            ("why?<system-reminder>\\nnote</system-reminder>", "why?"),
            ("look: <pasted_content id=\\\"1\\\">a log</pasted_content> there", "look: a log there"),
            // The user's own, and one that is not closed.
            ("a <div>b</div> c", "a <div>b</div> c"),
            ("a <my-tag> b </div>", "a <my-tag> b </div>"),
        ] {
            XCTAssertEqual(texts(user("\"\(message)\"")), [said], message)
        }
        XCTAssertEqual(texts(user(#""<command-name>/clear</command-name><command-args></command-args>""#)), [])
    }

    func testABrokenLineSaysNothing() {
        let line = user(#""fix it""#)
        for broken in ["", "{", "null", "[]", #""type":"user""#, #"{"type":"user"}"#, #"{"type":"user","message":{"content":5}}"#,
                       #"{"type":"user","message":"a"}"#, line + "}", "\u{0}" + line] {
            XCTAssertEqual(texts(broken), [], broken)
        }
        for end in stride(from: 1, to: line.utf8.count, by: 7) {
            XCTAssertEqual(texts(String(line.prefix(end))), [], "cut off after \(end)")
        }
    }
}
