import Foundation

/// Finds a field's string in lines of JSON with no spaces, as Claude Code writes its transcripts, by the bytes and without
/// decoding the lines: a pattern (NSRegularExpression) took most of the second it took to list 200 sessions (#795).
struct JSONField {
    private static let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")
    /// The field's name, and the quote its string starts with.
    private let start: Data

    init(_ name: String) {
        start = Data("\"\(name)\":\"".utf8)
    }

    /// The first of its strings in data, nil when that cannot be read or there is none. One cut off at data's end is none.
    func first(in data: Data) -> String? { string(in: data, options: []) }

    /// The last of its strings in data that is not cut off at data's end, nil when it cannot be read or there is none.
    func last(in data: Data) -> String? { string(in: data, options: .backwards) }

    private func string(in data: Data, options: Data.SearchOptions) -> String? {
        var rest = data.startIndex..<data.endIndex
        while let found = data.range(of: start, options: options, in: rest) {
            if let end = end(of: data[found.upperBound...]) {
                // As text and back, so that bytes that are no UTF-8 do not make it unreadable.
                let string = Data(String(decoding: data[(found.upperBound - 1)...end], as: UTF8.self).utf8)
                return try? JSONSerialization.jsonObject(with: string, options: .fragmentsAllowed) as? String
            }
            guard options == .backwards else { return nil }
            rest = data.startIndex..<found.lowerBound
        }
        return nil
    }

    /// Where the quote is that ends the string; nil without one.
    private func end(of string: Data) -> Data.Index? {
        var index = string.startIndex
        while index < string.endIndex, string[index] != Self.quote { index += string[index] == Self.backslash ? 2 : 1 }
        return index < string.endIndex ? index : nil
    }
}
