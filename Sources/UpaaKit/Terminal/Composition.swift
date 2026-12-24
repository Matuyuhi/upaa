import Foundation

/// Who has a key that went through the input method (IME): IME, or the program. macOS does not say which key an answer of
/// IME's is for, nor that one is still to come (#653). So all that macOS tells the view comes here, in its order, and nothing
/// else decides on it.
struct Composition {
    /// A key that macOS is asked about.
    struct Key {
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

    enum Owner: Equatable {
        /// The program gets the key, with the text it types.
        case program(String)
        /// The program gets only the text that IME enters, if any.
        case inputMethod(enters: String)
    }

    /// How long macOS waits for IME's answer to a key.
    static let timeout: TimeInterval = 3

    /// Whether IME may be composing, until it enters or leaves out its text or macOS leaves a key to the view. It also is
    /// while there is no marked text: macOS takes that away when IME is slow, and gives it late when IME just started.
    private var mayCompose = false
    /// The key that macOS is asked about now, what it inserted since, and whether it left the key to the view.
    private var key: Key?
    private var inserted = ""
    private var isLeft = false

    mutating func begin(_ key: Key) {
        self.key = key
        inserted = ""
        isLeft = false
    }

    /// macOS inserts the text. Gives it back when no key is asked about, as for the character viewer or a click on a candidate:
    /// the program gets it at once.
    mutating func insert(_ text: String) -> String? {
        guard key != nil else { return text }
        inserted += text
        return nil
    }

    /// macOS leaves the key to the view (doCommand).
    mutating func leave() { isLeft = true }

    /// macOS is done with the key, now, and there is marked text or not.
    mutating func end(now: TimeInterval, isMarked: Bool) -> Owner {
        guard let key else { return .program("") }
        self.key = nil
        // What macOS does by itself when IME did not answer in time tells nothing: IME may still compose.
        let isAnswered = now - key.asked < Self.timeout
        let isOwn = inserted == key.own
        // Any other text than the key's own was entered by IME, which composes no more, unless there is new marked text.
        if isAnswered && isLeft || !inserted.isEmpty && !isOwn { mayCompose = false }

        // Keys during composition belong to IME, also a Space after macOS took the composed text away.
        if key.wasMarked || isMarked || !isAnswered && mayCompose && inserted == " " {
            mayCompose = isMarked || isOwn || !isAnswered
            // Not a Space alone: macOS puts it in place of the composed text when IME is slow, and IME still converts. Any
            // other key's own character is entered, as an accent such as é and Korean's ㅋㅋ are that too.
            return .inputMethod(enters: inserted == " " ? "" : inserted)
        }
        // IME also has a letter that gave no text, and a key such as Return that macOS did not leave to the view while IME
        // composes. macOS is silent without any IME for Control-Q and for a letter that is held down.
        if inserted.isEmpty, !key.hasControl, !(key.isLetter && key.isRepeat) {
            if key.isLetter { mayCompose = true }
            if mayCompose { return .inputMethod(enters: "") }
        }
        return .program(inserted)
    }
}
