import Foundation

/// upaa-askpass, the program that ssh runs for a question instead of asking in the terminal, where Claude Code's screen is
/// (#540): upaa under another name (a link that scripts/build-app.sh makes). It passes the question to the app, whose
/// box over the pane asks it (AskpassServer), and prints the answer for ssh to read. It fails without one, and ssh then
/// goes on as without a password.
enum Askpass {
    static let name = "upaa-askpass"
    /// Where the pane's shell finds this program, for its claude function (Resources/shell-integration).
    static let programVariable = "UPAA_ASKPASS"
    /// Where this program finds the app's socket.
    static let socketVariable = "UPAA_ASKPASS_SOCKET"
    /// What kind of question it is, when it is not one for a password ("confirm" and "none", ssh(1)).
    private static let hintVariable = "SSH_ASKPASS_PROMPT"

    /// ssh gives the question as the one argument.
    static func run(_ arguments: [String]) -> Int32 {
        let environment = ProcessInfo.processInfo.environment
        guard let question = arguments.first, let path = environment[socketVariable],
              let answer = try? RemoteControl.exchange([question, environment[hintVariable] ?? ""], at: path), answer.code == 0
        else { return 1 }
        FileHandle.standardOutput.write(Data(answer.text + Array("\n".utf8)))
        return 0
    }
}
