/// What calls for the user in the Dock while upaa is behind other apps.
enum DockCall {
    /// A bell, a program's notification or a question about the clipboard.
    case bell
    /// A question of an ssh's (PaneQuestions), which gives up after a while.
    case question
}
