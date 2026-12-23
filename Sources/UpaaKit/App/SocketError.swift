/// Why the app's socket gave no answer.
enum SocketError: Error {
    /// Nothing listens there.
    case closed
    case unanswered
    case cutOff
    /// A system call failed, with its errno.
    case system(Int32)
}
