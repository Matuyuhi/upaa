import Foundation

/// Who has a key that went through the input method (IME): IME, or the program. macOS does not say which key an answer of
/// IME's is for, nor that one is still to come (#653). So all that macOS tells the view comes here, in its order, and nothing
/// else decides on it.
struct Composition {
    /// How long macOS waits for IME's answer to a key.
    static let timeout: TimeInterval = 3
    /// Control-J, K and L, with which macOS's Japanese input converts to hiragana, katakana and letters. The program would
    /// start a new line, delete the rest of the line and clear the screen (#676).
    private static let converting: [String?] = ["\n", "\u{0B}", "\u{0C}"]
    /// Return and Escape, which every IME takes while it composes: it enters its text, or takes it back.
    private static let entering = "\r", cancelling = "\u{1B}"

    /// Whether IME may be composing, until it enters or leaves out its text or macOS leaves a key to the view. It also is
    /// while there is no marked text: macOS takes that away when IME is slow, and gives it late when IME just started.
    private var mayCompose = false
    /// The key that macOS is asked about now, what it inserted since, and whether it left the key to the view.
    private var key: CompositionKey?
    private var inserted = ""
    private var isLeft = false

    mutating func begin(_ key: CompositionKey) {
        self.key = key
        inserted = ""
        isLeft = false
    }

    /// macOS inserts the text. Gives it back when no key is asked about, as for the character viewer or when the input source
    /// is changed during composition (#663): the program gets it at once.
    mutating func insert(_ text: String) -> String? {
        // Any other text than the key's own was entered by IME, which composes no more, unless there is new marked text.
        if !text.isEmpty, text != key?.own { mayCompose = false }
        guard key != nil else { return text }
        inserted += text
        return nil
    }

    /// Whether the text that macOS inserts is only the Space or Return that IME did not take, in place of an answer. It is
    /// none of IME's, so the marked text stays until the key's end, or until IME changes it.
    func isUntaken(_ text: String) -> Bool {
        key?.wasMarked == true && inserted.isEmpty && text == key?.own && [" ", Self.entering].contains(text)
    }

    /// macOS leaves the key to the view (doCommand).
    mutating func leave() {
        isLeft = true
        if key == nil { mayCompose = false }
    }

    /// macOS is done with the key, now, and there is marked text or not.
    mutating func end(now: TimeInterval, isMarked: Bool) -> KeyOwner {
        guard let key else { return .program("") }
        self.key = nil
        // What macOS does by itself when IME did not answer in time tells nothing: IME may still compose.
        let isAnswered = now - key.asked < Self.timeout
        let isOwn = inserted == key.own
        if isAnswered && isLeft { mayCompose = false }

        // IME forgot its text, which still shows: macOS's own Japanese input can, in any app, while it starts (#687).
        if key.wasMarked, isMarked, isAnswered, isOwn || isLeft, let own = key.own, [Self.entering, Self.cancelling].contains(own) {
            mayCompose = false
            return .shownText(isEntered: own == Self.entering)
        }
        // Keys during composition belong to IME, also a Space before macOS gives its marked text.
        if key.wasMarked || isMarked || !isAnswered && mayCompose && inserted == " " {
            mayCompose = isMarked || isOwn || !isAnswered
            // Not a Space alone: macOS puts it in place of the composed text when IME is slow, and IME still converts. Any
            // other key's own character is entered, as an accent such as é and Korean's ㅋㅋ are that too.
            return .inputMethod(enters: inserted == " " ? "" : inserted)
        }
        // IME also has a letter that gave no text, and a key such as Return that macOS did not leave to the view while IME
        // composes. macOS is silent without any IME for Control-Q and for a letter that is held down.
        if inserted.isEmpty, !key.hasControl || Self.converting.contains(key.own), !(key.isLetter && key.isRepeat) {
            if key.isLetter { mayCompose = true }
            if mayCompose { return .inputMethod(enters: "") }
        }
        return .program(inserted)
    }
}
