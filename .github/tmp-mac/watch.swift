// TEMPORARY: prints the input source each time it changes, as another app sees it (#723).
import Carbon
import Foundation
func now() -> String {
    let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    let id = Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(source, kTISPropertyInputSourceID)).takeUnretainedValue() as String
    return String(id.split(separator: ".").last ?? "?")
}
setvbuf(stdout, nil, _IOLBF, 0)
var last = ""
func look(_ how: String) {
    let id = now()
    guard id != last else { return }
    last = id
    print("SRC \(String(format: "%.3f", ProcessInfo.processInfo.systemUptime)) \(id) \(how)")
}
DistributedNotificationCenter.default().addObserver(
    forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: nil) { _ in look("told") }
Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in look("seen") }
RunLoop.main.run()
