/// One key press (release). Same layout as UpaaKeyEvent in Sources/CUpaaCore.
pub const KeyEvent = extern struct {
    /// macOS virtual key code.
    key_code: u16,
    action: Action,
    /// The sum of the Mods values.
    mods: u8 = 0,
    /// Character for the same key pressed without modifiers. 0 if unknown.
    unshifted_codepoint: u32 = 0,
    /// Text this key produces (UTF-8). null if none.
    text: ?[*]const u8 = null,
    text_len: usize = 0,
    /// Option types as Alt in this press (macos-option-as-alt, which Swift reads with the side of the Option key): text
    /// is the key's without Option, and the encoder puts ESC before it.
    option_as_alt: bool = false,

    pub const Action = enum(u8) { release = 0, press = 1, repeat = 2 };

    pub const Mods = struct {
        pub const shift = 1 << 0;
        pub const ctrl = 1 << 1;
        pub const alt = 1 << 2;
        pub const super = 1 << 3;
    };
};
