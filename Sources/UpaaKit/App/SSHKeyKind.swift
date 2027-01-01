import Foundation

/// A key that ssh can log in with, by what the warning about old ones needs to know (SSHKeyWarning, #806).
enum SSHKeyKind {
    /// On curves shorter than 384 bits, which NIST asks to replace. In a security key and as a certificate too.
    case ed25519, p256
    /// Any other, such as P-384, RSA, or ML-DSA together with Ed25519.
    case other

    private static let p256Bits = "256"
    /// What the type of a key in a security key, and of a certificate, ends with.
    private static let endings = ["-CERT", "-SK"]

    /// line is one of ssh-add -l or ssh-keygen -l: the bits, the fingerprint, the comment and, in brackets, the type.
    init(listed line: Substring) {
        var type = line.split(separator: " ").last ?? ""
        guard type.hasPrefix("("), type.hasSuffix(")") else { self = .other; return }
        type = type.dropFirst().dropLast()
        for ending in Self.endings where type.hasSuffix(ending) { type = type.dropLast(ending.count) }
        switch type {
        case "ED25519": self = .ed25519
        case "ECDSA" where line.hasPrefix(Self.p256Bits + " "): self = .p256
        default: self = .other
        }
    }
}
