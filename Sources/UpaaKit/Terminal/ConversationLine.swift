import Foundation

/// A line of a Claude Code transcript, for what the user and Claude said in it: not what tools gave, nor what Claude Code
/// put in by itself. Most of a transcript is that.
struct ConversationLine: Decodable {
    private let type: String
    private let message: Message?
    private let attachment: Queued?
    /// Who a line of the type user is from; nil in what older versions wrote.
    private let origin: Origin?
    /// Put in by Claude Code: what a command of the user's stands for, or a note.
    private let isMeta: Bool?
    /// Said to or by a subagent, which older versions wrote into the same file.
    private let isSidechain: Bool?
    /// The summary that /compact goes on from.
    private let isCompactSummary: Bool?
    private let isApiErrorMessage: Bool?

    private struct Origin: Decodable {
        let kind: String
    }

    private struct Message: Decodable {
        let content: Content
    }

    /// A message the user sent while Claude was at work.
    private struct Queued: Decodable {
        let type: String
        let prompt: Content?
        let commandMode: String?
        let origin: Origin?
    }

    /// A text, or a list of parts, of which those of the type text have one.
    private struct Content: Decodable {
        let texts: [String]

        private struct Part: Decodable {
            let type: String
            let text: String?
        }

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) {
                texts = [text]
            } else {
                texts = try value.decode([Part].self).compactMap { $0.type == "text" ? $0.text : nil }
            }
        }
    }

    /// One of these is in every line that can have what was said, as Claude Code writes it (JSON with no spaces). In a text
    /// the quotes have backslashes.
    private static let wanted = [#""type":"user""#, #""type":"assistant""#, #""type":"queued_command""#].map { Array($0.utf8) }
    /// In a line with what a tool gave, which can be MBs.
    private static let toolResult = Array(#""type":"tool_result""#.utf8)
    /// What Claude Code writes as if the user had said it: a command after ! and what it printed, what a / command
    /// printed, and that the user pressed Escape.
    private static let notSaid = ["<bash-", "<local-command-", "[Request interrupted by user"]
    /// What Claude Code puts into what the user said, such as the lines selected in an editor: in a tag of two words, which
    /// HTML's own tags are not.
    private static let putIn = try! NSRegularExpression(pattern: #"<([a-z]+(?:[-_][a-z]+)+)(?:\s[^>]*)?>"#)
    /// Those of them with the user's own words: what follows a / command, and what was pasted.
    private static let ownWords: Set<String> = ["command-args", "pasted_content"]

    /// What was said in the line: nothing in one that is broken, or was cut off while it was written.
    static func texts(in line: UnsafeRawBufferPointer) -> [String] {
        guard wanted.contains(where: line.has), !line.has(toolResult),
              let read = try? JSONDecoder().decode(ConversationLine.self, from: Data(line)) else { return [] }
        return read.texts
    }

    private var texts: [String] {
        guard isSidechain != true else { return [] }
        switch type {
        case "assistant":
            return isApiErrorMessage == true ? [] : message?.content.texts ?? []
        case "user":
            guard isMeta != true, isCompactSummary != true, (origin?.kind ?? "human") == "human" else { return [] }
            return (message?.content.texts ?? []).compactMap(Self.own)
        case "attachment":
            guard let attachment, attachment.type == "queued_command", (attachment.commandMode ?? "prompt") == "prompt",
                  (attachment.origin?.kind ?? "human") == "human" else { return [] }
            return (attachment.prompt?.texts ?? []).compactMap(Self.own)
        default:
            return []
        }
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
