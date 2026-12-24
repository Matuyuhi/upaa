import Foundation

let real = CommandLine.arguments[1], folder = CommandLine.arguments[2]
enum Wait { case exit, handler }

func run(_ path: String, _ arguments: [String], _ wait: Wait, without: Bool = false) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    if without {
        var variables = ProcessInfo.processInfo.environment
        variables["DEVELOPER_DIR"] = nil
        process.environment = variables
    }
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    let done = DispatchSemaphore(value: 0)
    if wait == .handler { process.terminationHandler = { _ in done.signal() } }
    try! process.run()
    _ = output.fileHandleForReading.readDataToEndOfFile()
    if wait == .handler { done.wait() } else { process.waitUntilExit() }
}

func measure(_ name: String, _ body: (Int) -> Void) {
    var times: [Double] = []
    for index in 0..<21 {
        let start = Date()
        body(index)
        times.append(Date().timeIntervalSince(start) * 1000)
    }
    let sorted = times.sorted()
    print(String(format: "%@: first %.0f, median %.0f, longest %.0f ms", name, times[0], sorted[10], sorted[20]))
}

measure("true, waitUntilExit") { _ in run("/usr/bin/true", [], .exit) }
measure("true, terminationHandler") { _ in run("/usr/bin/true", [], .handler) }
measure("/usr/bin/git --version, waitUntilExit") { _ in run("/usr/bin/git", ["--version"], .exit) }
measure("/usr/bin/git --version, terminationHandler") { _ in run("/usr/bin/git", ["--version"], .handler) }
measure("/usr/bin/git --version without DEVELOPER_DIR") { _ in run("/usr/bin/git", ["--version"], .handler, without: true) }
measure("Xcode's git --version, waitUntilExit") { _ in run(real, ["--version"], .exit) }
measure("Xcode's git --version, terminationHandler") { _ in run(real, ["--version"], .handler) }
measure("sh -c") { _ in run("/bin/sh", ["-c", "printf x"], .handler) }
measure("zsh -f -c") { _ in run("/bin/zsh", ["-f", "-c", "printf x"], .handler) }
measure("xcrun --find git") { _ in run("/usr/bin/xcrun", ["--find", "git"], .handler) }
for (name, path) in [("/usr/bin/git", "/usr/bin/git"), ("Xcode's git", real)] {
    let base = folder + "/" + (path == real ? "a" : "b")
    measure(name + " init") { run(path, ["init", "-q", "-b", "main", base + String($0)], .handler) }
    measure(name + " add") { index in
        try! "before\n".write(toFile: base + String(index) + "/note.txt", atomically: true, encoding: .utf8)
        run(path, ["-C", base + String(index), "add", "."], .handler)
    }
    measure(name + " commit") { run(path, ["-C", base + String($0), "-c", "user.name=t", "-c", "user.email=t@localhost", "commit", "-qm", "first"], .handler) }
    measure(name + " status") { run(path, ["-C", base + String($0), "status", "--porcelain=v1"], .handler) }
}
