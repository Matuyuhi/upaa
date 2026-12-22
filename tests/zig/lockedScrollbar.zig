const std = @import("std");
const vt = @import("ghostty");
const Session = @import("core").Session;

/// The scroller's rows, read under the lock.
pub fn lockedScrollbar(self: *Session) vt.GhosttyTerminalScrollbar {
    self.lock();
    defer self.unlock();
    return self.get(vt.GhosttyTerminalScrollbar, vt.GHOSTTY_TERMINAL_DATA_SCROLLBAR);
}
