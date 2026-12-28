// Takes macOS's Japanese input out of the ones to choose from, as on a Mac that never had it.
import Carbon
func id(_ source: TISInputSource) -> String {
    Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(source, kTISPropertyInputSourceID)).takeUnretainedValue() as String
}
let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
for source in all where id(source).hasPrefix("com.apple.inputmethod.Kotoeri") { TISDisableInputSource(source) }
usleep(300_000)
