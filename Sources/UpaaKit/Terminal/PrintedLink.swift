import Foundation

/// What Cmd-click opens in a pane.
enum PrintedLink: Equatable {
    /// A web address, or a file link (file://).
    case address(String)
    /// A file that is there, at a line (#682) or not (#811).
    case place(FilePlace, file: URL)

    /// The link in text, a hyperlink's target or a word on the screen: with byte, that the pointer is on, the web address or
    /// the place there, or else the first address. An address comes first, as it can hold what reads like a place. folders
    /// are those a relative path may start from; with nil, the paths are not this Mac's.
    init?(in text: String, at byte: Int?, folders: () -> [String]?) {
        let pointer = byte.map { text.utf8.index(text.startIndex, offsetBy: $0) }
        let addresses = Links.find(in: text)
        if let address = addresses.first(where: { Self.has($0, at: pointer, in: text) }) {
            self = .address(address)
            return
        }
        let places = FilePlace.written(in: text, at: pointer)
        if !places.isEmpty, let folders = folders() {
            for place in places {
                guard let file = place.file(in: folders) else { continue }
                self = .place(place, file: file)
                return
            }
        }
        guard let address = addresses.first ?? (URL(string: text)?.isFileURL == true ? text : nil) else { return nil }
        self = .address(address)
    }

    /// Whether part is in text where the pointer is, or anywhere without one.
    private static func has(_ part: String, at pointer: String.Index?, in text: String) -> Bool {
        guard let pointer else { return true }
        var start = text.startIndex
        while let found = text.range(of: part, options: .literal, range: start..<text.endIndex), found.lowerBound <= pointer {
            if pointer < found.upperBound { return true }
            start = found.upperBound
        }
        return false
    }

    /// Its part of the text, which is underlined.
    var text: String {
        switch self {
        case .address(let address): address
        case .place(let place, _): place.text
        }
    }
}
