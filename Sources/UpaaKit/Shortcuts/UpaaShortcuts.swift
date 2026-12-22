import AppIntents

// Actions of upaa for the Shortcuts app and Siri (#363). Each runs in upaa, which opens first when it is not running.
// Reading a pane and typing into it follow its tab's setting, as the upaa command does (RemoteControl).
// scripts/build-app.sh writes what macOS reads about them (Metadata.appintents) into the app.

/// The phrases Siri knows the actions by. They also show in the Shortcuts app without a shortcut made first.
struct UpaaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenWaitingTab(), phrases: ["Open the waiting tab in \(.applicationName)"])
        AppShortcut(intent: NewTab(), phrases: ["Open a new tab in \(.applicationName)"])
        AppShortcut(intent: OpenTab(), phrases: ["Open a tab in \(.applicationName)"])
        AppShortcut(intent: SendText(), phrases: ["Send text to a tab in \(.applicationName)"])
    }
}
