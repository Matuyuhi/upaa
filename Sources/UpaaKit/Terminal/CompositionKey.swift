import Foundation

/// A key that macOS is asked about, for Composition.
struct CompositionKey {
    /// Its own character, which macOS inserts when IME does not answer in time.
    var own: String?
    /// Whether it types a character, unlike Return and the arrows.
    var isLetter: Bool
    var isRepeat = false
    var hasControl = false
    /// When macOS was asked, in seconds, and whether there was marked text then.
    var asked: TimeInterval
    var wasMarked: Bool
}
