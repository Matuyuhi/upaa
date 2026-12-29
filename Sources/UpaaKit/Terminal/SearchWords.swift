import Foundation

/// The words typed into a search field: a text has them when every one is in it, in any order, whatever their case.
struct SearchWords {
    private let words: [String]
    private let raw: RawWords

    init(_ typed: String) {
        words = typed.split(whereSeparator: \.isWhitespace).map(String.init)
        raw = RawWords(words)
    }

    var isEmpty: Bool { words.isEmpty }

    func all(in text: String) -> Bool {
        words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }

    /// Whether a text in the line of a transcript can have them all. Told from its bytes, so most lines need no decoding.
    func canBe(in line: UnsafeRawBufferPointer) -> Bool {
        raw.canBe(in: line)
    }

    /// Every place in the text that has one of the words, by where it starts. They can overlap.
    func places(in text: String) -> [Range<String.Index>] {
        words.flatMap { word in
            var found: [Range<String.Index>] = [], from = text.startIndex
            while let place = text.range(of: word, options: .caseInsensitive, range: from ..< text.endIndex, locale: .current) {
                found.append(place)
                from = place.upperBound
            }
            return found
        }.sorted { $0.lowerBound < $1.lowerBound }
    }
}
