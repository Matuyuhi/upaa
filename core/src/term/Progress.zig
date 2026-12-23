/// What a program reports of its progress. Same values as UPAA_PROGRESS_* in Sources/CUpaaCore.
pub const Progress = enum(u8) { none, percent, failed, busy, paused };
