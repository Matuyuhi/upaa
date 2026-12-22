// tis list | tis now | tis select <id>
import Carbon
import Foundation
func string(_ s: TISInputSource, _ k: CFString) -> String {
    TISGetInputSourceProperty(s, k).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
}
func flag(_ s: TISInputSource, _ k: CFString) -> Bool {
    TISGetInputSourceProperty(s, k).map { CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque($0).takeUnretainedValue()) } ?? false
}
let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
switch CommandLine.arguments[1] {
case "list": for s in all where string(s, kTISPropertyInputSourceID).contains("apan") || string(s, kTISPropertyInputSourceID).contains("otoeri") || flag(s, kTISPropertyInputSourceIsEnabled) {
    print(string(s, kTISPropertyInputSourceID), "enabled", flag(s, kTISPropertyInputSourceIsEnabled), "selected", flag(s, kTISPropertyInputSourceIsSelected)) }
case "now": print(string(TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID))
default:
    for s in all where string(s, kTISPropertyInputSourceID) == CommandLine.arguments[2] {
        print("enable", TISEnableInputSource(s), "select", TISSelectInputSource(s))
    }
    usleep(500_000)
    print("now", string(TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID))
}
