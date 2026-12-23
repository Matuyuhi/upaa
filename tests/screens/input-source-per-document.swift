// Turns on or off an input source for each document. Only this function of HIToolbox's does so for the login session, which
// does not look at the defaults again.
import Carbon
let carbon = dlopen("/System/Library/Frameworks/Carbon.framework/Carbon", RTLD_NOW)
let set = unsafeBitCast(dlsym(carbon, "TSMSetTextInputGlobalProperty"), to: (@convention(c) (CFString, CFTypeRef) -> Void).self)
set("TextInputGlobalPropertyPerContextInput" as CFString, CommandLine.arguments[1] == "on" ? kCFBooleanTrue : kCFBooleanFalse)
CFRunLoopRunInMode(.defaultMode, 1, false)
