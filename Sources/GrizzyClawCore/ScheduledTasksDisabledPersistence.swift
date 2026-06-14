import Foundation

public extension Notification.Name {
    static let grizzyClawScheduledTasksDisabledDidChange = Notification.Name("GrizzyClawScheduledTasksDisabledDidChange")
}

private struct ScheduledTasksDisabledFile: Codable {
    var disabledTaskIds: [String]

    enum CodingKeys: String, CodingKey {
        case disabledTaskIds = "disabled_task_ids"
    }
}

/// Persists disabled scheduled task IDs to `scheduled_tasks_disabled.json`.
public enum ScheduledTasksDisabledPersistence {
    public static func load(from url: URL = GrizzyClawPaths.scheduledTasksDisabledJSON) -> Set<String> {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(ScheduledTasksDisabledFile.self, from: data)
        else { return [] }
        return Set(file.disabledTaskIds)
    }

    public static func save(_ disabled: Set<String>, to url: URL = GrizzyClawPaths.scheduledTasksDisabledJSON) throws {
        try GrizzyClawPaths.ensureUserDataDirectoryExists()
        let file = ScheduledTasksDisabledFile(disabledTaskIds: disabled.sorted())
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(file)
        try data.write(to: url, options: .atomic)
        NotificationCenter.default.post(name: .grizzyClawScheduledTasksDisabledDidChange, object: nil)
    }
}
