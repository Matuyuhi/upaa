import Foundation

/// What Cmd-click opens in a pane.
enum PrintedLink: Equatable {
    /// A web address, or a file link (file://).
    case address(String)
    /// A line of a file that is there (#682).
    case place(FilePlace, file: URL)

    /// The link in text, a hyperlink's target or a word on the screen. A web address comes first, as it can hold what reads
    /// like a place. folders are those a relative path may start from; with nil, the paths are not this Mac's.
    init?(in text: String, folders: () -> [String]?) {
        if let address = Links.find(in: text).first {
            self = .address(address)
            return
        }
        let places = FilePlace.written(in: text)
        if !places.isEmpty, let folders = folders() {
            for place in places {
                guard let file = place.file(in: folders) else { continue }
                self = .place(place, file: file)
                return
            }
        }
        guard URL(string: text)?.isFileURL == true else { return nil }
        self = .address(text)
    }

    /// Its part of the text, which is underlined.
    var text: String {
        switch self {
        case .address(let address): address
        case .place(let place, _): place.text
        }
    }
}
