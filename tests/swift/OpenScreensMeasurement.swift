import XCTest
@testable import UpaaKit

/// Throwaway: how long the parts of OpenScreens take (#511). To be taken out before the review.
@MainActor
final class OpenScreensMeasurement: XCTestCase {
    private func median(_ rounds: Int = 21, _ work: () throws -> Void) rethrows -> String {
        var times: [Double] = []
        for _ in 0..<rounds {
            let start = DispatchTime.now().uptimeNanoseconds
            try work()
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        times.sort()
        return String(format: "%.2f ms (%.2f to %.2f)", times[rounds / 2], times[0], times[rounds - 1])
    }

    func testMeasure() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-measure-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let closed = ClosedTabs(days: 1, folder: folder)
        let scripts = [
            ("empty", "printf ready; read _"),
            ("log of 6000 lines of 60", "awk 'BEGIN { for (i = 0; i < 6000; i++) printf \"%06d a line of a build log as long as most of them are, more or less\\n\", i }'; printf ready; read _"),
            ("6000 lines, a color for each word", "awk 'BEGIN { for (i = 0; i < 6000; i++) { for (j = 0; j < 20; j++) printf \"\\033[38;2;%d;%d;200m%05d\", i % 256, j * 9, i * j % 99999; print \"\" } }'; printf ready; read _"),
        ]
        for (name, script) in scripts {
            let session = try XCTUnwrap(TerminalSession(cols: 120, rows: 40, command: script))
            XCTAssertTrue(session.waitForText("ready"), name)
            let id = UUID()
            let pane = LastPane(session: nil, cwd: "/tmp", colors: TabColors(), window: 0, tab: id.uuidString, index: 0, places: [])
            var screens: [[UInt8]] = []
            let read = median { screens = [session.history()] }
            let tab = ClosedTabs.Tab(id: id, title: "a", index: 0, closed: Date(), screens: screens, panes: [pane], pane: pane)
            var new: URL?
            var writes: [String] = []
            writes.append(median { new = ClosedTabs.write(tab, screens: screens, in: folder) })
            let put = median {
                new = ClosedTabs.write(tab, screens: [], in: folder)
                XCTAssertTrue(closed.put(new, for: id))
            }
            print("measure: \(name): \(screens[0].count / 1024) KiB, read \(read), write \(writes[0]), empty file and rename \(put)")
        }
        let window = try WindowOfNumberedPanes()
        for _ in 0..<9 { window.tabs.newTab(nil) }
        print("measure: openTabs of 10 tabs on the main thread: \(median { XCTAssertEqual(window.tabs.openTabs.count, 10) })")

        let clear = Process()
        let out = Pipe()
        clear.executableURL = URL(fileURLWithPath: "/bin/sh")
        clear.arguments = ["-c", "sw_vers -productVersion; TERM=xterm-256color /usr/bin/clear | xxd"]
        clear.standardOutput = out
        try clear.run()
        clear.waitUntilExit()
        print("measure: clear: \(String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))")
    }
}
