import Darwin
import Foundation

/// Other processes, as the kernel tells of them rather than as they do themselves.
enum Processes {
    /// How many parents of a process are looked at.
    private static let maxParents = 64
    /// The room proc_pidpath takes for a path (PROC_PIDPATHINFO_MAXSIZE, which Swift does not see).
    private static let pathRoom = 4 * Int(MAXPATHLEN)

    /// The room for processes that start while they are listed.
    private static let spareRoom = 64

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

    /// The process's number and when it started, which tell it apart from every other, also from a later one with the same
    /// number. nil when none runs.
    static func name(of pid: pid_t) -> String? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return "\(pid) \(info.pbi_start_tvsec).\(info.pbi_start_tvusec)"
    }

    /// Whether the process with the name (name(of:)) still runs.
    static func runs(_ name: String) -> Bool {
        name.split(separator: " ").first.flatMap { pid_t($0) }.map { self.name(of: $0) == name } ?? false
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

    /// The processes that can read what the process prints. nil unless that goes into a pipe.
    static func readers(ofOutputOf pid: pid_t) -> Set<pid_t>? {
        guard let output = pipe(STDOUT_FILENO, of: pid) else { return nil }
        var all = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + spareRoom)
        let count = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.stride))
        return Set(all.prefix(Int(max(0, count))).filter { other in
            files(of: other).contains { $0.proc_fdtype == UInt32(PROX_FDTYPE_PIPE) && pipe($0.proc_fd, of: other)?.this == output.other }
        })
    }

    /// This end of the pipe that a process has as a file, and the other end; nil when the file is no pipe.
    private static func pipe(_ file: Int32, of pid: pid_t) -> (this: UInt64, other: UInt64)? {
        var info = pipe_fdinfo()
        let size = Int32(MemoryLayout<pipe_fdinfo>.stride)
        guard proc_pidfdinfo(pid, file, PROC_PIDFDPIPEINFO, &info, size) == size else { return nil }
        return (info.pipeinfo.pipe_handle, info.pipeinfo.pipe_peerhandle)
    }

    /// The files a process has open; none for another user's.
    private static func files(of pid: pid_t) -> [proc_fdinfo] {
        let size = MemoryLayout<proc_fdinfo>.stride
        let room = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)) / size
        guard room > 0 else { return [] }
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: room)
        let read = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(room * size))
        return Array(files.prefix(Int(max(0, read)) / size))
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
