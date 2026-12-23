/// What a blocked program needs from the user (OSC 7501). Same values as UPAA_NEED_* in Sources/CUpaaCore.
pub const Need = enum(u8) { unsaid, permission, answer, login };
