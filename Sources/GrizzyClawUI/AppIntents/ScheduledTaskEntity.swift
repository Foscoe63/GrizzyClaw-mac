import AppIntents
import GrizzyClawCore

/// AppEntity representing a scheduled task, discoverable in Shortcuts.app.
struct ScheduledTaskEntity: AppEntity {
    nonisolated(unsafe) static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Scheduled Task")

    nonisolated(unsafe) static var defaultQuery = ScheduledTaskEntityQuery()

    var id: String
    var name: String
    var cron: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(cron)"
        )
    }
}

struct ScheduledTaskEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ScheduledTaskEntity] {
        let tasks = (try? ScheduledTasksPersistence.load()) ?? []
        return tasks
            .filter { identifiers.contains($0.taskId) }
            .map { ScheduledTaskEntity(id: $0.taskId, name: $0.name, cron: $0.cron) }
    }

    func suggestedEntities() async throws -> [ScheduledTaskEntity] {
        let tasks = (try? ScheduledTasksPersistence.load()) ?? []
        return tasks.map { ScheduledTaskEntity(id: $0.taskId, name: $0.name, cron: $0.cron) }
    }
}
