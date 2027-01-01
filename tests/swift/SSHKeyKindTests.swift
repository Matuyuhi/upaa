import XCTest
@testable import UpaaKit

/// Which keys count as old (#806), from the lines of ssh-add -l and ssh-keygen -l.
final class SSHKeyKindTests: XCTestCase {
    func testOnlyKeysOnCurvesShorterThan384BitsAreOld() {
        for (line, kind) in [
            ("256 SHA256:l4KQ me@mac (ED25519)", .ed25519),
            ("256 SHA256:l4KQ no comment (ED25519-SK)", .ed25519),
            ("256 SHA256:l4KQ me (ED25519-CERT)", .ed25519),
            ("256 SHA256:l4KQ me (ED25519-SK-CERT)", .ed25519),
            ("256 SHA256:l4KQ me (ECDSA)", .p256),
            ("256 SHA256:l4KQ me (ECDSA-SK)", .p256),
            ("384 SHA256:l4KQ me (ECDSA)", .other),
            ("521 SHA256:l4KQ me (ECDSA)", .other),
            ("3072 SHA256:l4KQ me (RSA)", .other),
            // Together with ML-DSA, it is a post-quantum key.
            ("512 SHA256:l4KQ me (MLDSA44-ED25519)", .other),
            // The comment is the user's own.
            ("3072 SHA256:l4KQ old (ED25519) key (RSA)", .other),
            // Cut off, or in another form than today's.
            ("256 SHA256:l4KQ me (ED25519", .other),
            ("256 SHA256:l4KQ me ED25519", .other),
            ("()", .other),
            ("", .other),
        ] as [(String, SSHKeyKind)] {
            XCTAssertEqual(SSHKeyKind(listed: Substring(line)), kind, line)
        }
    }
}
