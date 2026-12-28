import Foundation

/// What the user wrote when Claude Code asked them about a tool: what to do instead of one they declined, what they added to
/// a yes, and their own answers to Claude's questions. It is in the line with what the tool gave, which is left out.
enum ToolReply {
    /// Who decided on the tool, when it was the user. A rule or a hook decides on most, where nobody wrote anything.
    private static let user = "user_"
    private static let byUser = Array(#""source":"\#(user)"#.utf8)
    private static let declined = Array(#""decision":"reject""#.utf8)
    /// One of these is in a line with words of the user's for a tool they allowed: a text after what the tool gave, or Claude's
    /// questions. A file that was read says it is a text too, but not after another part. As long as they can be, since a
    /// longer one is found faster.
    private static let withWords = [#"},{"type":"text","text":""#, #""questions":[{"question":""#].map { Array($0.utf8) }
    /// What is looked at of every line, which can be MBs: after who decided come only ids, the folder and the branch, about 300
    /// bytes. There are tens of thousands of lines, so twice as much of each shows in the time a search takes.
    private static let endLength = 2048
    /// What Claude Code writes in place of an answer that was not given.
    private static let noAnswer = ["(notes only)", "[No preference]", "[User dismissed", "[User did not answer", "The user did not answer"]

    /// Whether the line can have one. Most of a transcript is lines that do not, and decoding one takes several times as long.
    static func canBe(in line: UnsafeRawBufferPointer) -> Bool {
        let end = UnsafeRawBufferPointer(rebasing: line.suffix(endLength))
        return end.has(byUser) && (end.has(declined) || withWords.contains(where: line.has))
    }

    static func texts(of entry: NSDictionary) -> [String] {
        guard let decision = entry["permissionDecision"] as? NSDictionary,
              (decision["source"] as? String)?.hasPrefix(user) == true else { return [] }
        let declined = entry["userFeedback"] as? String
        // Added to a yes, it is a text of its own after what the tool gave.
        let added = decision["decision"] as? String == "accept"
            ? ConversationLine.texts(of: (entry["message"] as? NSDictionary)?["content"]) : []
        return [declined].compactMap { $0 } + added + answers(in: entry["toolUseResult"] as? NSDictionary)
    }

    /// The answers to Claude's questions with words of the user's own, and the notes to them. What other tools gave has no
    /// questions and answers here.
    private static func answers(in result: NSDictionary?) -> [String] {
        guard let result, let questions = result["questions"] as? [NSDictionary],
              let answers = result["answers"] as? NSDictionary else { return [] }
        let notes = result["annotations"] as? NSDictionary
        return questions.flatMap { question -> [String?] in
            guard let asked = question["question"] as? String else { return [] }
            let options = (question["options"] as? [NSDictionary] ?? []).compactMap { $0["label"] as? String }
            return [(answers[asked] as? String).flatMap { isOwn($0, options) ? $0 : nil },
                    (notes?[asked] as? NSDictionary)?["notes"] as? String]
        }.compactMap { $0 } + [result["response"] as? String].compactMap { $0 }
    }

    /// Whether an answer is more than options that were picked. Several are in one text, with commas between them and quotes
    /// around one that has a comma.
    private static func isOwn(_ answer: String, _ options: [String]) -> Bool {
        guard !noAnswer.contains(where: answer.hasPrefix) else { return false }
        // The longest first: one can be the start of another.
        let rest = options.sorted { $0.count > $1.count }.reduce(answer) { $0.replacingOccurrences(of: $1, with: "") }
        return rest.contains { !" ,\"".contains($0) }
    }
}
