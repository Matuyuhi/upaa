import AppIntents

/// Every tab, with what its Claude Code is doing.
struct ListTabs: AppIntent {
    static var title: LocalizedStringResource = "List Tabs"
    static var description = IntentDescription("Gives upaa’s tabs, with their folders and what Claude Code is doing in them.")

    func perform() async throws -> some IntentResult & ReturnsValue<[PaneEntity]> {
        .result(value: try await PaneQuery().suggestedEntities())
    }
}
