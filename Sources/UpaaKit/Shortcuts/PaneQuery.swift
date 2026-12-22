import AppIntents
import AppKit

struct PaneQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [Int]) async throws -> [PaneEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [PaneEntity] {
        ((NSApp.delegate as? AppDelegate)?.windows ?? []).flatMap(\.panes).map(PaneEntity.init)
    }
}
