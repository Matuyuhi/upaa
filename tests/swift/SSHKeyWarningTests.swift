import XCTest
@testable import UpaaKit

/// What upaa says of the keys that an ssh can log in with (#806).
@MainActor
final class SSHKeyWarningTests: XCTestCase {
    func testItNamesTheOldKeysOnlyWhenAllAreOld() {
        for (keys, named) in [
            ([.ed25519], "ed25519"),
            ([.p256], "P-256"),
            ([.ed25519, .p256], "ed25519 and P-256"),
        ] as [(Set<SSHKeyKind>, String)] {
            XCTAssertEqual(SSHKeyWarning.line(for: keys), "⚠ Set up to use \(named) keys. P-384 is recommended.")
        }
        for keys in [[], [.other], [.ed25519, .other], [.p256, .other], [.ed25519, .p256, .other]] as [Set<SSHKeyKind>] {
            XCTAssertNil(SSHKeyWarning.line(for: keys))
        }
    }
}
