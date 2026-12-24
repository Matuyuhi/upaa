import Foundation

extension Process {
    /// Runs the program and returns what it wrote, once it has ended. waitUntilExit, called when the program had just
    /// closed its output, took a tenth of a second to notice the end on the CI Mac, on every run (#430).
    func output() throws -> Data {
        let output = Pipe(), ended = DispatchSemaphore(value: 0)
        standardOutput = output
        terminationHandler = { _ in ended.signal() }
        try run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        ended.wait()
        return data
    }
}
