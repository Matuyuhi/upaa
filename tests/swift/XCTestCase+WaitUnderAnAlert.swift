import AppKit
import XCTest

extension XCTestCase {
    /// Opens an alert, and closes it once isTrue is, or after limit seconds. The alert, like an open menu, runs the main run
    /// loop in a mode of its own, where what waits for the usual one does not come.
    @MainActor
    func waitUnderAnAlert(limit: TimeInterval = 20, until isTrue: @escaping () -> Bool) {
        _ = NSApplication.shared
        let end = Date(timeIntervalSinceNow: limit)
        let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
            guard isTrue() || Date() > end else { return }
            timer.invalidate()
            MainActor.assumeIsolated {
                NSApp.stopModal()
                // The alert's loop looks at that only after an event.
                if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                    NSApp.postEvent(event, atStart: true)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        NSAlert().runModal()
    }
}
