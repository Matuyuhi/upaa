import Foundation

/// A Unix socket of the app's that only this user may connect to, open until this is let go.
final class SocketListener {
    private let path: String
    private let source: DispatchSourceRead

    /// How many clients may wait to be accepted at once.
    private static let backlog: Int32 = 8
    /// How long an answer may wait for a client that does not read it.
    private static let answerTimeout = 10

    /// Calls onClient on the main thread with the socket of each client, whose owner closes it. nil when it cannot open.
    init?(path: String, onClient: @escaping (Int32) -> Void) {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        unlink(path)
        // Only this user may connect (0600).
        let mask = umask(0o077)
        let bound = RemoteControl.withAddress(path) { bind(fd, $0, $1) }
        umask(mask)
        guard bound == 0, listen(fd, Self.backlog) == 0 else {
            NSLog("upaa: cannot open %@: %s", path, strerror(errno))
            Darwin.close(fd)
            return nil
        }
        self.path = path
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            var one: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            // A client that is stopped and never goes on gives up its answer after this, instead of holding a thread.
            var limit = timeval(tv_sec: Self.answerTimeout, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            onClient(client)
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
    }

    deinit {
        source.cancel()
        unlink(path)
    }
}
