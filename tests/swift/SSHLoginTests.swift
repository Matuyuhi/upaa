import XCTest
@testable import UpaaKit

/// What macOS's own ssh tells of the keys it can log in with (#806), with keys and settings made for the test.
final class SSHLoginTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        // Short, since the address of the agent's socket has little room.
        folder = URL(fileURLWithPath: "/private/tmp/upaa-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        for (name, type, bits) in [("ed25519", "ed25519", "256"), ("p256", "ecdsa", "256"), ("p384", "ecdsa", "384")] {
            try run("/usr/bin/ssh-keygen", "-q", "-t", type, "-b", bits, "-N", "", "-f", path(name))
        }
        // A key with a passphrase, and without its public half beside it.
        try run("/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "a passphrase", "-f", path("locked"))
        try FileManager.default.removeItem(atPath: path("locked.pub"))
        // And the public half alone, of a key that is elsewhere.
        try FileManager.default.copyItem(atPath: path("p256.pub"), toPath: path("half.pub"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }

    private func run(_ program: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        _ = try process.output()
        XCTAssertEqual(process.terminationStatus, 0, arguments.joined(separator: " "))
    }

    /// An ssh to prod, with these settings for it.
    private func login(_ settings: String, arguments: [String] = ["prod"], agent: String = "") throws -> SSHLogin {
        try "Host prod\n\(settings)\n".write(toFile: path("config"), atomically: true, encoding: .utf8)
        return SSHLogin(program: "/usr/bin/ssh", arguments: ["-F", "config"] + arguments, folder: folder.path, agent: agent)
    }

    private func keys(_ login: SSHLogin) throws -> Set<SSHKeyKind>? { login.keys(with: try XCTUnwrap(login.settings())) }

    func testTheKindsOfTheFilesThatAreThereAreTold() throws {
        for (files, kinds) in [
            (["ed25519"], [.ed25519]),
            (["p256", "ed25519", "nowhere"], [.ed25519, .p256]),
            (["ed25519", "p384"], [.ed25519, .other]),
            (["locked"], [.ed25519]),
            (["half"], [.p256]),
            (["nowhere"], []),
        ] as [([String], Set<SSHKeyKind>)] {
            let login = try login(files.map { "IdentityFile \(path($0))" }.joined(separator: "\n"))
            XCTAssertEqual(try keys(login), kinds, files.joined(separator: " "))
        }
        XCTAssertNil(try keys(login("IdentityFile \(path("config"))")), "a file that is no key")
    }

    func testTheKeyOnTheCommandLineCountsFromTheFolder() throws {
        let login = try login("User me\nHostName 192.0.2.1", arguments: ["-i", "p256", "-p", "2222", "prod", "ls", "-l"])
        XCTAssertEqual(login.settings()?.destination, "me@192.0.2.1:2222")
        XCTAssertEqual(login.settings()?.files, [path("p256")])
    }

    func testTheAgentsKeysCountUnlessOnlyTheFilesDo() throws {
        let agent = Process()
        agent.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-agent")
        agent.arguments = ["-D", "-a", path("agent")]
        agent.standardOutput = FileHandle.nullDevice
        try agent.run()
        defer { agent.terminate(); agent.waitUntilExit() }
        let end = Date(timeIntervalSinceNow: 20)
        while !FileManager.default.fileExists(atPath: path("agent")), Date() < end { usleep(10_000) }
        let file = "IdentityFile \(path("ed25519"))"
        XCTAssertEqual(try keys(login(file, agent: path("agent"))), [.ed25519], "an agent without keys")
        let add = Process()
        add.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-add")
        add.arguments = ["-q", path("p384")]
        add.environment = ["SSH_AUTH_SOCK": path("agent")]
        _ = try add.output()
        XCTAssertEqual(try keys(login(file, agent: path("agent"))), [.ed25519, .other])
        XCTAssertEqual(try keys(login(file + "\nIdentityAgent \(path("agent"))")), [.ed25519, .other])
        XCTAssertEqual(try keys(login(file + "\nIdentitiesOnly yes", agent: path("agent"))), [.ed25519])
        XCTAssertEqual(try keys(login(file, agent: path("no-agent"))), [.ed25519], "nothing answers there")
    }

    /// ssh ran the command for the connection already.
    func testACommandInTheSettingsIsNotRunAgain() throws {
        let login = try login("Match host prod exec \"touch \(path("ran"))\"\nUser me")
        XCTAssertNil(login.settings())
        XCTAssertFalse(FileManager.default.fileExists(atPath: path("ran")))
    }

    func testTheUsersLogIsLeftAlone() throws {
        XCTAssertNil(try login("", arguments: ["-v", "-E", path("log"), "prod"]).settings())
        XCTAssertFalse(FileManager.default.fileExists(atPath: path("log")))
    }
}
