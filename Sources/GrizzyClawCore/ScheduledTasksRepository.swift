import Foundation

public enum ScheduledTasksRepositoryError: LocalizedError, Sendable {
    case taskNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .taskNotFound(let id):
            return "Scheduled task not found: \(id)"
        }
    }
}

/// **Single entry point for scheduled task definition mutations.**
///
/// All creates, updates, and deletes must go through this type so disk writes and
/// ``Notification.Name.grizzyClawScheduledTasksDidChange`` stay consistent for the Scheduler UI,
/// MCP tools, and the native cron service.
///
/// Read-only access: ``load(from:)``. Do not call ``ScheduledTasksPersistence/save(_:to:)`` directly.
public enum ScheduledTasksRepository {
    public static func load(from url: URL? = nil) throws -> [ScheduledTaskRecord] {
        try ScheduledTasksPersistence.load(from: url)
    }

    @discardableResult
    public static func create(
        name: String,
        cron: String,
        message: String,
        mcpPostAction: MCPPostActionRecord? = nil,
        workspaceId: String? = nil,
        userId: String = "gui_user",
        to url: URL? = nil
    ) throws -> ScheduledTaskRecord {
        var tasks = try load(from: url)
        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
        let record = ScheduledTaskRecord(
            taskId: "task_\(suffix)",
            userId: userId,
            name: name,
            cron: cron,
            message: message,
            mcpPostAction: mcpPostAction,
            workspaceId: workspaceId
        )
        tasks.append(record)
        try replaceAll(tasks, to: url)
        return record
    }

    @discardableResult
    public static func update(
        taskId: String,
        name: String,
        cron: String,
        message: String,
        mcpPostAction: MCPPostActionRecord? = nil,
        workspaceId: String? = nil,
        to url: URL? = nil
    ) throws -> ScheduledTaskRecord {
        var tasks = try load(from: url)
        guard let index = tasks.firstIndex(where: { $0.taskId == taskId }) else {
            throw ScheduledTasksRepositoryError.taskNotFound(taskId)
        }
        tasks[index].name = name
        tasks[index].cron = cron
        tasks[index].message = message
        tasks[index].mcpPostAction = mcpPostAction
        tasks[index].workspaceId = workspaceId
        try replaceAll(tasks, to: url)
        return tasks[index]
    }

    public static func delete(taskId: String, to url: URL? = nil) throws {
        var tasks = try load(from: url)
        let before = tasks.count
        tasks.removeAll { $0.taskId == taskId }
        guard tasks.count < before else {
            throw ScheduledTasksRepositoryError.taskNotFound(taskId)
        }
        try replaceAll(tasks, to: url)
        var disabled = ScheduledTasksDisabledPersistence.load()
        if disabled.remove(taskId) != nil {
            try ScheduledTasksDisabledPersistence.save(disabled)
        }
    }

    /// Removes every scheduled task and clears the disabled sidecar.
    @discardableResult
    public static func deleteAll(to url: URL? = nil) throws -> Int {
        let tasks = try load(from: url)
        let count = tasks.count
        guard count > 0 else { return 0 }
        try replaceAll([], to: url)
        try ScheduledTasksDisabledPersistence.save([])
        return count
    }

    /// Replaces the on-disk task list and posts ``Notification.Name.grizzyClawScheduledTasksDidChange``.
    public static func replaceAll(_ tasks: [ScheduledTaskRecord], to url: URL? = nil) throws {
        try ScheduledTasksPersistence.save(tasks, to: url)
    }
}
