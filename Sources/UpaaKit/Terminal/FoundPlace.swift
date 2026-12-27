import Foundation

/// Where a conversation has the words looked for, as a list shows it: a line of text around the first place, with what
/// looks like a key hidden.
struct FoundPlace {
    let text: String
    /// The words in it, for bold.
    let words: [NSRange]
    /// How many more messages of the conversation have them.
    let others: Int

    /// How many characters come before the first word. The list cuts the line's end where it has no more room, and it has
    /// none for more than this many.
    private static let lead = 14
    private static let most = 200
    /// How much of the message on each side is looked at for keys: more than what shows, so that one that goes on past it is
    /// still long enough to be told.
    private static let around = 400
    private static let hidden = String(repeating: "•", count: 12)

    /// nil when the message has none of the words.
    init?(of words: SearchWords, in message: String, others: Int) {
        guard let first = words.places(in: message).first else { return nil }
        let from = message.index(first.lowerBound, offsetBy: -Self.around, limitedBy: message.startIndex) ?? message.startIndex
        let to = message.index(first.lowerBound, offsetBy: Self.around, limitedBy: message.endIndex) ?? message.endIndex
        // A key that starts or ends just inside there would be too short to be told, and hidden keys take less room, so its
        // piece could show. It goes with what is joined to it.
        var before = message[from ..< first.lowerBound], after = message[first.upperBound ..< max(to, first.upperBound)]
        let ends = { (character: Character) in !character.isASCII || character.isWhitespace }
        if from > message.startIndex, let end = before.firstIndex(where: ends) { before = before[end...] }
        if to < message.endIndex, let end = after.lastIndex(where: ends) { after = after[...end] }
        let near = message[before.startIndex ..< after.endIndex].split(whereSeparator: \.isWhitespace).joined(separator: " ").plainLine
        guard let place = words.places(in: near).first else { return nil }

        let keys = HiddenKeys.ranges(in: near)
        var start = near.index(place.lowerBound, offsetBy: -Self.lead, limitedBy: near.startIndex) ?? near.startIndex
        if let key = keys.first(where: { $0.contains(start) }) { start = key.lowerBound }
        var line = from > message.startIndex || start > near.startIndex ? "…" : "", at = start
        for key in keys where key.lowerBound >= start {
            line += near[at ..< key.lowerBound]
            line += Self.hidden
            at = key.upperBound
        }
        line += near[at...]
        text = String(line.prefix(Self.most))
        self.words = words.places(in: text).map { [text] in NSRange($0, in: text) }
        self.others = others
    }
}
