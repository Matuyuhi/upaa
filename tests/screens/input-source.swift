// Prints the input source in use, after switching to the one given. With "changes" in its place, prints it again whenever
// another one is in use, until it is killed.
import Carbon
import Foundation
func id(_ source: TISInputSource) -> String {
    Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(source, kTISPropertyInputSourceID)).takeUnretainedValue() as String
}
func current() -> String { id(TISCopyCurrentKeyboardInputSource().takeRetainedValue()) }
if CommandLine.arguments.dropFirst().first == "changes" {
    setvbuf(stdout, nil, _IOLBF, 0)
    var last = ""
    // What a process has as the current one follows the others' changes only while its run loop runs.
    Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
        if current() != last { last = current(); print("input source:", last) }
    }
    RunLoop.main.run()
}
if let wanted = CommandLine.arguments.dropFirst().first {
    let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
    // An input method's mode, whose name starts with the input method's, can be on only when that is.
    for source in all.filter({ wanted.hasPrefix(id($0)) }).sorted(by: { id($0).count < id($1).count }) {
        TISEnableInputSource(source)
        if id(source) == wanted { TISSelectInputSource(source) }
    }
    usleep(500_000)
}
print(current())
