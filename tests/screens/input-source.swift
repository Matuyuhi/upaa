// Prints the input source in use, after switching to the one given.
import Carbon
func id(_ source: TISInputSource) -> String {
    Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(source, kTISPropertyInputSourceID)).takeUnretainedValue() as String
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
print(id(TISCopyCurrentKeyboardInputSource().takeRetainedValue()))
