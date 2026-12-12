import AppIntents
import GrizzyClawCore

/// AppEntity representing a GrizzyClaw workspace / agent, discoverable in Shortcuts.app.
struct WorkspaceEntity: AppEntity {
    nonisolated(unsafe) static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Workspace")

    nonisolated(unsafe) static var defaultQuery = WorkspaceEntityQuery()

    var id: String
    var name: String
    var icon: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: icon.map { "\($0)" },
            image: nil
        )
    }
}

struct WorkspaceEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WorkspaceEntity] {
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        return index.workspaces
            .filter { identifiers.contains($0.id) }
            .map { WorkspaceEntity(id: $0.id, name: $0.name, icon: $0.icon) }
    }

    func suggestedEntities() async throws -> [WorkspaceEntity] {
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        return index.workspaces.map { WorkspaceEntity(id: $0.id, name: $0.name, icon: $0.icon) }
    }
}
