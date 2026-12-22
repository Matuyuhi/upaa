import Foundation
@testable import UpaaKit

extension TerminalSession {
    /// How long a script may take to print what a test waits for, on a busy machine.
    private static let limit: TimeInterval = 5

    /// Waits until the screen shows text. The main queue does not run meanwhile, so what the program reported before
    /// the text still waits there. Returns whether it came.
    func waitForText(_ text: String) -> Bool {
        let end = Date(timeIntervalSinceNow: Self.limit)
        while !plainText().contains(text) {
            guard Date() < end else { return false }
            usleep(10_000)
        }
        return true
    }
}
