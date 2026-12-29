import Foundation

/// The words looked for, as the bytes of a transcript's line have them. A line that surely does not have them all needs no
/// decoding, which takes most of the time of a search. It never says no to a line whose text has them (SearchWords.all).
struct RawWords {
    /// In UTF-8, with small letters for A to Z. A word that can be written in more ways is left out: any line can have it.
    private let words: [[UInt8]]

    init(_ words: [String]) {
        self.words = words.filter { $0.unicodeScalars.allSatisfy(Self.isWrittenOneWay) }.map { $0.utf8.map(Self.small) }
    }

    func canBe(in line: UnsafeRawBufferPointer) -> Bool {
        words.allSatisfy { Self.has($0, in: line) } || Self.canHideWords(line)
    }

    /// Whether a text has the character only as itself, but for the case of A to Z and for what canHideWords finds: ASCII that
    /// JSON writes without a backslash, kana and the usual kanji.
    private static func isWrittenOneWay(_ character: Unicode.Scalar) -> Bool {
        switch character {
        case "\"", "\\": false
        case "!" ... "~", "ぁ" ... "ゖ", "ァ" ... "ヺ", "ー", "\u{4E00}" ... "\u{9FFF}": true
        default: false
        }
    }

    private static func small(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte) ? byte + (UInt8(ascii: "a") - UInt8(ascii: "A")) : byte
    }

    private static func has(_ word: [UInt8], in line: UnsafeRawBufferPointer) -> Bool {
        guard let first = word.first else { return true }
        guard line.count >= word.count else { return false }
        for start in 0 ... line.count - word.count where small(line[start]) == first {
            var length = 1
            while length < word.count, small(line[start + length]) == word[length] { length += 1 }
            if length == word.count { return true }
        }
        return false
    }

    /// Whether the line can have a word that its bytes do not show: a character written as \u… or \/, a closing tag, since
    /// what Claude Code put in is taken out with its tags and joins what is around it, or a character that a search takes for
    /// another, such as ß for ss, or か and its mark for が. Those are looked for by the first bytes of what is harmless, and
    /// accents, Greek, Hangul and all that is not listed counts as one.
    private static func canHideWords(_ line: UnsafeRawBufferPointer) -> Bool {
        let firstOfSeveral: UInt8 = 0xC0
        for at in line.indices {
            let byte = line[at]
            guard byte >= firstOfSeveral || byte == UInt8(ascii: "\\") || byte == UInt8(ascii: "<") else { continue }
            let next = at + 1 < line.count ? line[at + 1] : 0, last = at + 2 < line.count ? line[at + 2] : 0
            switch (byte, next, last) {
            case (UInt8(ascii: "\\"), UInt8(ascii: "u"), _), (UInt8(ascii: "\\"), UInt8(ascii: "/"), _),
                 (UInt8(ascii: "<"), UInt8(ascii: "/"), _):
                return true
            case (..<firstOfSeveral, _, _):
                continue
            case (0xE2, 0x84, 0xAA), (0xE3, 0x82, 0x99 ... 0x9A):
                // The Kelvin sign, which is a K, and the marks that make か into が and は into ぱ.
                return true
            case (0xE2 ... 0xE9, _, _), (0xEF, 0xBC..., _), (0xF0, 0x9F, _):
                // Punctuation, arrows and symbols, kana and kanji, full-width and half-width characters, and emoji.
                continue
            default:
                return true
            }
        }
        return false
    }
}
