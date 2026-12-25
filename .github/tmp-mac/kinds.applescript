use framework "AppKit"
use scripting additions
set board to current application's NSPasteboard's generalPasteboard()
set out to "kinds: " & ((board's types()'s componentsJoinedByString:" ") as text)
set held to board's stringForType:"public.utf8-plain-text"
if held is missing value then return out & linefeed & "text: none"
return out & linefeed & "text: '" & (held as text) & "'"
