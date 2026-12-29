import XCTest
@testable import UpaaKit

/// What the user wrote when they were asked about a tool, in the line with what the tool gave. The lines are as Claude Code
/// 2.1.334 and 2.1.358 write them, with the fields that nothing reads left out.
final class ToolReplyTests: XCTestCase {
    private func texts(_ line: String) -> [String] {
        Array(line.utf8).withUnsafeBytes { ConversationLine.texts(in: $0, with: SearchWords("")) }
    }

    /// A line of what a tool gave: its text, what follows it in the message, and the fields after the message.
    private func record(_ gave: String, after: String = "", _ fields: String, by source: String, _ decision: String = "accept") -> String {
        #"{"parentUuid":"a","isSidechain":false,"type":"user","message":{"role":"user","content":[{"type":"tool_result","#
            + #""content":"\#(gave)","tool_use_id":"b"}\#(after)]},\#(fields),"toolResultScreened":false,"#
            + #""permissionDecision":{"decision":"\#(decision)","source":"\#(source)","reasonCode":"unknown"},"cwd":"/a","gitBranch":"main"}"#
    }

    private func declined(_ said: String) -> String {
        record("The tool use was rejected. The user said:\\n\(said)", #""toolUseResult":"Error: \#(said)","userFeedback":"\#(said)""#,
             by: "user_reject", "reject")
    }

    private func added(_ said: String) -> String {
        record("output", after: #",{"type":"text","text":"\#(said)"}"#, #""toolUseResult":{"stdout":"output","stderr":""}"#, by: "user_temporary")
    }

    /// The answer to one question with the options Top, Top bar and "Side, left".
    private func answered(_ answer: String, _ more: String = #","annotations":{}"#) -> String {
        record("The user answered: \(answer)", #""toolUseResult":{"questions":[{"question":"Which \"part\"?","header":"Part","options":["#
            + #"{"label":"Top","description":"d"},{"label":"Top bar","description":"d"},{"label":"Side, left","description":"d"}],"#
            + #""multiSelect":true}],"answers":{"Which \"part\"?":"\#(answer)"}\#(more)}"#, by: "user_temporary")
    }

    func testWhatTheUserWroteAboutAToolIsRead() {
        for (line, said) in [
            (declined("消さずに \\\"移動\\\" して"), ["消さずに \"移動\" して"]),
            (added("then run the tests"), ["then run the tests"]),
            // As a command's output ends, and one in parts.
            (added("then run the tests").replacingOccurrences(of: #""tool_use_id":"b"}"#, with: #""is_error":false}"#), ["then run the tests"]),
            (added("then run the tests").replacingOccurrences(of: #""content":"output""#, with: #""tool_use_id":"b","content":[{"type":"text","text":"output"}]"#)
                .replacingOccurrences(of: #","tool_use_id":"b"}"#, with: "}"), ["then run the tests"]),
            // Yes, and don't ask again, after a long output.
            (record(String(repeating: "a", count: 100_000), after: #",{"type":"text","text":"go on"}"#, #""toolUseResult":"a""#, by: "user_permanent"), ["go on"]),
            (answered("the bottom"), ["the bottom"]),
            (answered("Topmost"), ["Topmost"]),
            (answered("Top, \\\"the bottom, too\\\""), ["Top, \"the bottom, too\""]),
            (answered("(notes only)", #","annotations":{"Which \"part\"?":{"notes":"余白を広く"}}"#), ["余白を広く"]),
            (answered("Top", #","annotations":{},"response":"none of these""#), ["none of these"]),
        ] {
            XCTAssertEqual(texts(line), said, line)
        }
    }

    func testAnAnswerWithoutAWordOfTheUsersOwnIsNot() {
        for line in [
            answered("Top"), answered("Top bar"), answered("Top, Top bar, \\\"Side, left\\\""), answered("(notes only)"),
            answered("[No preference]"), answered(""),
            // A no, and a yes, without a word.
            record("The tool use was rejected.", #""toolUseResult":"User rejected tool use""#, by: "user_reject", "reject"),
            record("output", #""toolUseResult":{"stdout":"output"}"#, by: "user_temporary"),
            // Claude Code's own words, for "Chat about this".
            declined("The user wants to clarify these questions.\\n    This means they may have additional information"),
        ] {
            XCTAssertEqual(texts(line), [], line)
        }
    }

    func testWhatTheToolGaveIsNeverRead() {
        // All that is looked for, printed by a tool: as a text, and as fields.
        let gave = #"The user said:\nsecret \"userFeedback\":\"secret\",\"permissionDecision\":{\"source\":\"user_reject\"}"#
        let fields = #""userFeedback":"secret","permissionDecision":{"decision":"accept","source":"user_reject"},"answers":{"a":"secret"}"#
        for source in ["config", "hook", "classifier", "user_temporary"] {
            for result in [#""\#(gave)""#, "{\(fields)}", #"{"questions":"secret",\#(fields)}"#, "[{\(fields)}]"] {
                let line = record(gave, #""toolUseResult":\#(result),"mcpMeta":{\#(fields)}"#, by: source)
                XCTAssertEqual(texts(line), [], line)
            }
        }
        // Next to the user's words too.
        XCTAssertEqual(texts(record(gave, after: #",{"type":"text","text":"go on"}"#, #""toolUseResult":{\#(fields)}"#, by: "user_temporary")), ["go on"])
    }

    /// A text beside what the tool gave is the user's only when they were asked.
    func testATextThatNobodyWasAskedForIsNotRead() {
        for source in ["config", "hook", "classifier"] {
            XCTAssertEqual(texts(record("a", after: #",{"type":"text","text":"a note"}"#, #""toolUseResult":"a""#, by: source)), [], source)
        }
    }

    func testABrokenLineSaysNothing() {
        let line = declined("stop")
        for broken in [
            line + "}",
            line.replacingOccurrences(of: #""userFeedback":"stop""#, with: #""userFeedback":["stop"]"#),
            line.replacingOccurrences(of: #""userFeedback":"stop""#, with: #""userFeedback":null"#),
            answered("own").replacingOccurrences(of: #""answers":{"#, with: #""answers":[{"#).replacingOccurrences(of: #""own"}"#, with: #""own"}]"#),
            answered("own").replacingOccurrences(of: #""question":"#, with: #""question":5,"q":"#),
        ] {
            XCTAssertEqual(texts(broken), [], broken)
        }
        for end in stride(from: 1, to: line.utf8.count, by: 7) {
            XCTAssertEqual(texts(String(line.prefix(end))), [], "cut off after \(end)")
        }
    }
}
