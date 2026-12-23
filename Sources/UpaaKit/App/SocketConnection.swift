import Foundation

/// One run of the upaa command, or of upaa-askpass, from its request to its one answer. The command going away (Ctrl-C)
/// ends it, and takes down what still asks about it.
final class SocketConnection {
    private let fd: Int32
    private let source: DispatchSourceRead
    private var bytes: [UInt8] = []
    private var asked = false
    private let onEnd: (SocketConnection) -> Void
    /// The longest request taken, so that a stray client cannot fill the app's memory.
    private static let maxRequest = 1 << 20
    /// Takes down what asks about this request, or ends its wait.
    var withdraw: (() -> Void)?
    private(set) var isOpen = true

    init(fd: Int32, onRequest: @escaping (SocketConnection, [String]) -> Void, onEnd: @escaping (SocketConnection) -> Void) {
        self.fd = fd
        self.onEnd = onEnd
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            var chunk = [UInt8](repeating: 0, count: RemoteControl.chunkSize)
            let n = read(fd, &chunk, chunk.count)
            guard n > 0 else { return self.end() }
            guard !self.asked else { return }
            self.bytes += chunk[..<n]
            let start = RemoteControl.lengthSize
            guard self.bytes.count >= start else { return }
            let length = RemoteControl.length(self.bytes[...])
            guard length <= SocketConnection.maxRequest else { return self.answer(RemoteControl.usageCode, "upaa: request too long\n") }
            guard self.bytes.count >= start + length else { return }
            self.asked = true
            let arguments = self.bytes[start..<(start + length)].split(separator: 0, omittingEmptySubsequences: false)
                .dropLast().map { String(decoding: $0, as: UTF8.self) }
            onRequest(self, Array(arguments))
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
    }

    /// Sends the exit code, the text's length and the text (RemoteControl.exchange reads them), and closes the socket.
    func answer(_ code: UInt8, _ text: String) {
        let bytes = Array(text.utf8)
        end(sending: [code] + withUnsafeBytes(of: UInt32(bytes.count).littleEndian) { Array($0) } + bytes)
    }

    /// The bytes are written off the main thread, since a command that is stopped (Ctrl-Z) or does not read would
    /// otherwise hold the app once the answer is more than the socket holds.
    private func end(sending bytes: [UInt8] = []) {
        guard isOpen else { return }
        isOpen = false
        withdraw?()
        withdraw = nil
        onEnd(self)
        DispatchQueue.global().async { [fd, source] in
            _ = RemoteControl.writeAll(fd, bytes)
            source.cancel()
        }
    }
}
