import Foundation

/// A line of a Claude Code transcript, for what the user and Claude said in it: not what tools gave, nor what Claude Code
/// put in by itself. Most of a transcript is that.
enum ConversationLine {
    /// As Claude Code writes it: JSON with no spaces. In a text the quotes have backslashes.
    private static let type = Array(#""type":""#.utf8)
    /// The types of the lines that can have what was said, and of the attachment that can.
    private static let said = [#"user""#, #"assistant""#, #"attachment""#].map { Array($0.utf8) }
    private static let attachment = Array(#""attachment":"#.utf8)
    private static let queued = Array(#"queued_command""#.utf8)
    private static let claude = Array(#""type":"assistant""#.utf8)
    private static let text = Array(#""type":"text""#.utf8)
    /// In a line with what a tool gave, which can be MBs.
    private static let toolResult = Array(#""type":"tool_result""#.utf8)
    /// What Claude Code writes as if the user had said it: a command after ! and what it printed, what a / command
    /// printed, that the user pressed Escape, and that they would rather talk about Claude's questions.
    private static let notSaid = ["<bash-", "<local-command-", "[Request interrupted by user", "The user wants to clarify these questions."]
    /// What Claude Code puts into what the user said, such as the lines selected in an editor: in a tag of two words, which
    /// HTML's own tags are not.
    private static let putIn = try! NSRegularExpression(pattern: #"<([a-z]+(?:[-_][a-z]+)+)(?:\s[^>]*)?>"#)
    /// Those of them with the user's own words: what follows a / command, and what was pasted.
    private static let ownWords: Set<String> = ["command-args", "pasted_content"]

    /// What was said in the line with every word: nothing in one that is broken, or was cut off while it was written.
    static func texts(in line: UnsafeRawBufferPointer, with words: SearchWords) -> [String] {
        guard !isOfAnotherType(line) else { return [] }
        let ofTool = line.has(toolResult)
        guard !ofTool || ToolReply.canBe(in: line), words.canBe(in: line),
              // Only Claude's lines are always in parts, most of them without a text.
              ofTool || line.has(text) || !line.has(claude),
              // Not made into a Swift dictionary, which took a quarter of the time.
              let entry = try? JSONSerialization.jsonObject(with: Data(line)) as? NSDictionary,
              // Said to or by a subagent, which older versions wrote into the same file.
              !entry.is("isSidechain") else { return [] }
        return texts(of: entry, ofTool).filter(words.all)
    }

    /// Whether the line's start tells that nothing was said in it. That is before the first { inside it, where only the
    /// line's own fields are, or right after it.
    private static func isOfAnotherType(_ line: UnsafeRawBufferPointer) -> Bool {
        let inside = line.dropFirst().firstIndex(of: UInt8(ascii: "{")) ?? line.endIndex
        let start = UnsafeRawBufferPointer(rebasing: line[..<inside]), rest = line[inside...].dropFirst()
        if let end = start.end(of: type) { return !said.contains { line[end...].starts(with: $0) } }
        return start.suffix(attachment.count).elementsEqual(attachment) && rest.starts(with: type)
            && !rest.dropFirst(type.count).starts(with: queued)
    }

    private static func texts(of entry: NSDictionary, _ ofTool: Bool) -> [String] {
        let message = entry["message"] as? NSDictionary
        switch entry["type"] as? String {
        case "assistant":
            return entry.is("isApiErrorMessage") ? [] : texts(of: message?["content"])
        case "user":
            // Put in by Claude Code: what a command of the user's stands for, or a note, and the summary that /compact goes on
            // from.
            guard !entry.is("isMeta"), !entry.is("isCompactSummary"), isUsers(entry) else { return [] }
            return (ofTool ? ToolReply.texts(of: entry) : texts(of: message?["content"])).compactMap(own)
        case "attachment":
            // Sent while Claude was at work.
            guard let queued = entry["attachment"] as? NSDictionary, queued["type"] as? String == "queued_command",
                  queued["commandMode"] as? String ?? "prompt" == "prompt", isUsers(queued) else { return [] }
            return texts(of: queued["prompt"]).compactMap(own)
        default:
            return []
        }
    }

    /// Whether the user sent it, and not another program. Older versions did not write who did.
    private static func isUsers(_ entry: NSDictionary) -> Bool {
        (entry["origin"] as? NSDictionary)?["kind"] as? String ?? "human" == "human"
    }

    /// A message's content is a text, or a list of parts, of which those of the type text have one.
    static func texts(of content: Any?) -> [String] {
        if let text = content as? String { return [text] }
        return (content as? [NSDictionary] ?? []).compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
    }

    /// The user's own words in a text; nil without any.
    private static func own(_ text: String) -> String? {
        guard !notSaid.contains(where: text.hasPrefix) else { return nil }
        guard text.contains("</") else { return text }
        // A tag that is not closed is not looked for again: a pasted text can have thousands.
        var own = "", from = text.startIndex, open: Set<String> = []
        for match in putIn.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let start = Range(match.range, in: text), start.lowerBound >= from,
                  let name = Range(match.range(at: 1), in: text).map({ String(text[$0]) }), !open.contains(name) else { continue }
            guard let end = text.range(of: "</\(name)>", range: start.upperBound ..< text.endIndex) else {
                open.insert(name)
                continue
            }
            own += text[from ..< start.lowerBound]
            if ownWords.contains(name) { own += text[start.upperBound ..< end.lowerBound] }
            from = end.upperBound
        }
        own += text[from...]
        return own.allSatisfy(\.isWhitespace) ? nil : own
    }
}

private extension NSDictionary {
    func `is`(_ field: String) -> Bool { self[field] as? Bool == true }
}
