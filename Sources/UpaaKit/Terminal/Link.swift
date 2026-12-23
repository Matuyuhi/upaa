import Foundation

/// A web address a pane printed, as text or as the target of a hyperlink (OSC 8). The links panel lists them (#16).
struct Link: Equatable {
    let address: String
    /// When upaa first read it.
    let seen: Date
}
