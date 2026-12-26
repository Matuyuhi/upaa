import Foundation

/// One line of a text that would be typed into a pane or read by a program, as the question before that shows it.
struct TypedLine: Equatable {
    /// The line, with the characters that would not be seen written out (TypedText), and where in it those are.
    let text: String
    let unseen: [NSRange]
    /// What shows the line break after it, if any: ↵ where it presses Return, and ^J for a newline that is typed as one.
    let end: String?
}
