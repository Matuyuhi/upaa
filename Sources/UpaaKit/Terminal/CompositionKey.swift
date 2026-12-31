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

    /// Return or the keypad's Enter, with which every IME enters what it composes. Control-C types what Enter does.
    var isEntering: Bool { own == "\r" || own == "\u{03}" && !hasControl }
    /// Escape, with which every IME takes it back.
    var isCancelling: Bool { own == "\u{1B}" }
}
