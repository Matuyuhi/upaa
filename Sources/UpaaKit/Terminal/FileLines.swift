import Foundation

/// The lines of a file that can be very large, and written to or deleted meanwhile: read a part at a time, with only the
/// line it is at in memory.
enum FileLines {
    /// How much is read at a time.
    static let part = 256 << 10
    /// A line this long is left out. An entry of a transcript with a picture in it can have a few MB.
    static let longest = 8 << 20

    /// Calls each with every line, without its newline, as long as goesOn, which is asked before each part. A file that
    /// cannot be read has none.
    static func read(_ url: URL, while goesOn: () -> Bool, each: (UnsafeRawBufferPointer) -> Void) {
        let file = open(url.path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { return }
        defer { close(file) }
        var buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: part, alignment: 1)
        defer { buffer.deallocate() }
        /// How much of a line not ended yet is at the buffer's start, and whether that line is too long.
        var begun = 0, tooLong = false
        while goesOn() {
            if begun == buffer.count {
                if buffer.count < longest {
                    let larger = UnsafeMutableRawBufferPointer.allocate(byteCount: 2 * buffer.count, alignment: 1)
                    larger.copyMemory(from: UnsafeRawBufferPointer(buffer))
                    buffer.deallocate()
                    buffer = larger
                } else {
                    (begun, tooLong) = (0, true)
                }
            }
            let got = Darwin.read(file, buffer.baseAddress! + begun, buffer.count - begun)
            if got < 0, errno == EINTR { continue }
            guard got > 0 else {
                if begun > 0, !tooLong { each(UnsafeRawBufferPointer(rebasing: buffer[..<begun])) }
                return
            }
            let end = begun + got
            var start = 0, from = begun
            while let newline = memchr(buffer.baseAddress! + from, Int32(UInt8(ascii: "\n")), end - from) {
                let at = UnsafeRawPointer(newline) - UnsafeRawPointer(buffer.baseAddress!)
                if !tooLong { each(UnsafeRawBufferPointer(rebasing: buffer[start ..< at])) }
                tooLong = false
                (start, from) = (at + 1, at + 1)
            }
            begun = tooLong ? 0 : end - start
            memmove(buffer.baseAddress!, buffer.baseAddress! + start, begun)
        }
    }
}
