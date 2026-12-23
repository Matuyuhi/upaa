/// Why a pane could not start. Same values as UPAA_START_* in Sources/CUpaaCore.
pub const StartFailure = enum(u8) {
    other,
    /// As many terminals are open, in all apps together, as macOS allows (kern.tty.ptmx_max).
    no_terminals,
    /// upaa has as many files open as it may (file_limit).
    too_many_files,

    pub fn of(err: anyerror) StartFailure {
        return switch (err) {
            error.NoTerminals => .no_terminals,
            error.TooManyFiles => .too_many_files,
            else => .other,
        };
    }
};
