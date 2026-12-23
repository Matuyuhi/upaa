/// What a program says it is doing (OSC 7501). Same values as UPAA_STATUS_* in Sources/CUpaaCore.
pub const Status = enum(u8) { idle, working, done, blocked, failed, clear };
