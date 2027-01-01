import Foundation

/// What decides which keys an ssh can log in with, from what ssh -G prints (#806).
struct SSHSettings: Equatable {
    /// Where it connects to, with the names of ~/.ssh/config followed: user@host:port.
    let destination: String
    /// The files of its keys, which may not be there.
    let files: [String]
    /// The path of the agent whose keys it tries too; nil with none, or when it takes only those of its files from there.
    let agent: String?

    /// shellsAgent is the agent in the shell's SSH_AUTH_SOCK, "" without one, and folder the one ssh was started in. nil
    /// when it logs in without a key, or when its keys cannot be told for sure.
    init?(_ printed: String, shellsAgent: String, folder: String) {
        var values: [Substring: [String]] = [:]
        for line in printed.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count > 1 { values[parts[0], default: []].append(String(parts[1])) }
        }
        let value = { (key: Substring) in values[key]?.first }
        guard let user = value("user"), let host = value("hostname"), let port = value("port"),
              value("pubkeyauthentication") != "no", value("pubkeyauthentication") != "false",
              values["certificatefile"] == nil, value("pkcs11provider") ?? "none" == "none" else { return nil }
        destination = "\(user)@\(host):\(port)"

        let named = (values["identityfile"] ?? []).filter { $0 != "none" }
        var agent: String? = shellsAgent
        switch value("identityagent") {
        case nil, "SSH_AUTH_SOCK": break
        case "none": agent = nil
        case let path?: agent = path
        }
        if value("identitiesonly") == "yes" || agent == "" { agent = nil }
        // ssh fills these in later: %h for the host, ${HOME} and the like.
        guard !(named + [value("identityagent") ?? ""]).contains(where: { $0.contains("%") || $0.contains("$") }) else { return nil }
        let path = { (path: String) in
            URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: URL(fileURLWithPath: folder, isDirectory: true)).path
        }
        files = named.map(path)
        self.agent = agent.map(path)
    }
}
