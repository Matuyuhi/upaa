import Foundation

/// One line of a text that would be typed into a pane, as the question before that shows it.
struct TypedLine: Equatable {
    /// The line, with the characters that would not be seen written out (TypedText), and where in it those are.
    let text: String
    let unseen: [NSRange]
    /// Whether a line break ends the line. In the pane it presses Return.
    let pressesReturn: Bool
}
