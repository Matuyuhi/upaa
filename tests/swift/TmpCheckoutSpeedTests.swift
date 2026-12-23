import XCTest
@testable import UpaaKit

/// Temporary: how long one read of 20 tabs' folders takes (#489). Goes before the review.
final class TmpCheckoutSpeedTests: XCTestCase {
    func testSpeed() throws {
        let folder = try GitFolder()
        defer { try? folder.remove() }
        var folders: [String] = []
        for number in 0..<10 {
            try folder.repository("repo\(number)")
            try FileManager.default.createDirectory(atPath: folder.path("repo\(number)/a/b/c"), withIntermediateDirectories: true)
            try folder.git("worktree", "add", "-q", "-b", "side", folder.path("tree\(number)"), in: "repo\(number)")
            folders += [folder.path("repo\(number)/a/b/c"), folder.path("tree\(number)")]
        }
        func milliseconds(_ work: () -> Void) -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            work()
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        }
        print("TMP git for each of 20: \(milliseconds { for folder in folders { _ = GitChanges.branch(in: folder) } }) ms")
        let runs = (0..<20).map { _ in milliseconds { for folder in folders { XCTAssertNotNil(GitCheckout(of: folder)?.branch) } } }
        print("TMP files of 20, 20 times: \(runs.map { String(format: "%.2f", $0) }.joined(separator: " ")) ms")
    }
}
