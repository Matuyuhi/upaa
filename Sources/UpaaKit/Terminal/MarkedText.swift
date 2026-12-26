import AppKit
import CUpaaCore

/// Text being composed with an input method, and the part of it that is selected (#626).
struct MarkedText {
    let text: String
    /// The clause being converted, in bytes of the text's UTF-8. Empty while none is, at the insertion point.
    let selected: Range<Int>

    init() {
        self.init("", selected: NSRange(location: 0, length: 0))
    }

    /// string and selected are what NSTextInputClient gets: a string, attributed or not, and a range in its UTF-16.
    init(_ string: Any, selected: NSRange) {
        let attributed = string as? NSAttributedString
        text = attributed?.string ?? string as? String ?? ""
        let range = selected.length > 0 ? selected : attributed.flatMap(Self.thickPart) ?? selected
        let start = Self.byte(at: range.location, of: text)
        self.selected = start..<max(start, Self.byte(at: NSMaxRange(range), of: text))
    }

    /// The byte of the text's UTF-8 for a place in its UTF-16.
    func byte(at location: Int) -> Int { Self.byte(at: location, of: text) }

    /// An input method can give a place that is not in the text, NSNotFound among them.
    private static func byte(at location: Int, of text: String) -> Int {
        let utf16 = text.utf16
        let place = utf16.index(text.startIndex, offsetBy: min(max(location, 0), utf16.count))
        return text.utf8.distance(from: text.startIndex, to: place)
    }

    /// The part underlined thick, which is how an input method that does not select the clause shows it, as Google's does.
    /// nil where all of the text is, which tells no clause from text that is only typed.
    private static func thickPart(of string: NSAttributedString) -> NSRange? {
        var thick: NSRange?
        string.enumerateAttribute(.underlineStyle, in: NSRange(location: 0, length: string.length)) { style, range, stop in
            guard style as? Int == NSUnderlineStyle.thick.rawValue else { return }
            thick = range
            stop.pointee = true
        }
        return thick?.length == string.length ? nil : thick
    }

    /// Calls body with the text as the core takes it, valid only during the call.
    func withCore<Result>(_ body: (UnsafePointer<UpaaPreedit>) -> Result) -> Result {
        Array(text.utf8).withUnsafeBufferPointer { bytes in
            var preedit = UpaaPreedit(text: bytes.isEmpty ? nil : bytes.baseAddress, len: bytes.count,
                                      selected_start: selected.lowerBound, selected_len: selected.count)
            return body(&preedit)
        }
    }
}
