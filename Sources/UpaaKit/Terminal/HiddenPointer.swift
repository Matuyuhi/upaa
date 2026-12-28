import Foundation

/// Whether typing has to hide the pointer (#316). macOS keeps it hidden until it moves, and hiding it again at each key made
/// the key wait for the window server: 24 to 33 ms for one key in ten while a program draws on a full 5K screen (#752).
struct HiddenPointer {
    /// Where the pointer was when it was last hidden, nil where it may show.
    private var place: CGPoint?

    /// Typing hides the pointer, which is at place. Returns whether it may show, so that macOS has to be asked.
    mutating func hide(at place: CGPoint) -> Bool {
        defer { self.place = place }
        return place != self.place
    }

    /// Something else than moving may have shown the pointer.
    mutating func forget() { place = nil }
}
