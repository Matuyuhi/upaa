import CUpaaCore

/// What the shell's last command printed, or the one that runs so far, in zsh and fish (#702).
extension TerminalSession {
    /// Where it is, nil while a command runs, after one that printed nothing, and once the screen was cleared.
    var output: UpaaOutput? {
        var output = UpaaOutput()
        return upaa_session_output(handle, &output) ? output : nil
    }

    /// What the command that runs has printed so far (#809), nil without one, and while it has printed nothing or shows a
    /// full-screen program.
    var outputSoFar: UpaaOutput? {
        var output = UpaaOutput()
        return upaa_session_output_so_far(handle, &output) ? output : nil
    }

    /// Room for most outputs; a longer one is read again with room for all of it.
    private static let outputRoom = 64 * 1024
    private static let commandRoom = 1024

    /// Its text, with wrapped lines joined. "" once another command has ended.
    func text(of output: UpaaOutput) -> String {
        read(room: Self.outputRoom) { upaa_session_output_text(handle, output.id, $0, $1) }
    }

    /// The command line that printed it, with … after one that is longer than what the core keeps.
    func command(of output: UpaaOutput) -> String {
        var command = read(room: Self.commandRoom) { upaa_session_output_command(handle, output.id, $0, $1) }
        guard output.typed_cut else { return command }
        // It may be cut inside a character.
        while command.unicodeScalars.last == "\u{FFFD}" { command.unicodeScalars.removeLast() }
        return command + "…"
    }

    /// What copy gives, which returns the full length whatever fits.
    private func read(room: Int, _ copy: (UnsafeMutablePointer<UInt8>, Int) -> Int) -> String {
        var room = room
        while true {
            var length = 0
            let bytes = [UInt8](unsafeUninitializedCapacity: room) { buffer, count in
                length = copy(buffer.baseAddress!, room)
                count = min(length, room)
            }
            guard length > room else { return String(decoding: bytes, as: UTF8.self) }
            room = length
        }
    }
}
