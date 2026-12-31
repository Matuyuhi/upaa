/// Who has a key that went through the input method, as Composition decides.
enum KeyOwner: Equatable {
    /// The program gets the key, with the text it types.
    case program(String)
    /// The program gets only the text that the input method enters, if any.
    case inputMethod(enters: String)
    /// The program gets the composed text as it shows, and not the key, since the input method no longer has the text.
    case shownText
}
