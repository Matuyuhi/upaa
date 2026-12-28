import Foundation

extension RunLoop {
    /// Runs body on the main thread once what runs there now is over, for what may show an alert that waits for its answer
    /// (runModal). Not on the main queue, which would stand still under the alert, and with it every pane and the upaa
    /// command (#748). If an alert waits already, body comes after its answer, unless modes say otherwise.
    static func offMainQueue(inModes modes: [Mode] = [.default], _ body: @escaping @MainActor () -> Void) {
        main.perform(inModes: modes) { MainActor.assumeIsolated { body() } }
    }
}
