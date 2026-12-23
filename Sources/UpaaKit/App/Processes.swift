import Darwin
import Foundation

/// Other processes, as the kernel tells of them rather than as they do themselves.
enum Processes {
    /// How many parents of a process are looked at.
    private static let maxParents = 64
    /// The room proc_pidpath takes for a path (PROC_PIDPATHINFO_MAXSIZE, which Swift does not see).
    private static let pathRoom = 4 * Int(MAXPATHLEN)

    /// The process at the other end of a Unix socket.
    static func peer(of socket: Int32) -> pid_t? {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        return getsockopt(socket, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0 ? pid : nil
    }

    static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var length = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &length, nil, 0) == 0, length > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// The process, its parent, the parent's parent and so on, without launchd at the end.
    static func line(from pid: pid_t) -> [pid_t] {
        var line: [pid_t] = []
        var next: pid_t? = pid
        while let current = next, current > 1, line.count < maxParents {
            line.append(current)
            next = parent(of: current)
        }
        return line
    }

    /// The file the process runs, whatever it calls itself.
    static func path(of pid: pid_t) -> String? {
        var path = [UInt8](repeating: 0, count: pathRoom)
        let length = proc_pidpath(pid, &path, UInt32(path.count))
        return length > 0 ? String(decoding: path[..<Int(length)], as: UTF8.self) : nil
    }

    /// What the process was started with, its name first; empty when it cannot be read, as of another user's process.
    static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var length = 0
        // Into less room than everything takes, the kernel copies only zeros, so ask how much that is.
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &bytes, &length, nil, 0) == 0 else { return [] }
        return arguments(in: bytes[..<min(length, bytes.count)])
    }

    /// The arguments in what KERN_PROCARGS2 gives: how many they are, the path that was run, zeros, then the arguments and
    /// the environment, each with a zero after it. (core/src/term/typed_name.zig reads the name from it.)
    static func arguments(in started: ArraySlice<UInt8>) -> [String] {
        let countSize = MemoryLayout<Int32>.size
        guard started.count > countSize else { return [] }
        let count = Array(started.prefix(countSize)).withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        let rest = started.dropFirst(countSize).drop { $0 != 0 }.drop { $0 == 0 }
        guard count > 0, !rest.isEmpty else { return [] }
        return rest.split(separator: 0, maxSplits: count, omittingEmptySubsequences: false).prefix(count)
            .map { String(decoding: $0, as: UTF8.self) }
    }
}
