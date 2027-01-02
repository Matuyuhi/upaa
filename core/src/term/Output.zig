/// What the shell's last command printed (#702), or the one that runs so far: how it ended, and its rows. Same layout as
/// UpaaOutput in Sources/CUpaaCore.
pub const Output = extern struct {
    /// Another number for each command.
    id: u64,
    /// Its first row, counted from the view's top; negative above it.
    top: i64,
    rows: u32,
    /// The command's exit code; no meaning while it runs.
    code: i32,
    /// Its start is left out of the text: the scrollback no longer has it, or it is too long.
    cut: bool,
    /// What was typed for the command is longer than what upaa keeps of it.
    typed_cut: bool,
};
