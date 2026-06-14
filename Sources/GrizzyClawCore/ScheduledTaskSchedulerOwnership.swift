import Foundation

private struct SchedulerOwnerFile: Codable {
    var owner: String
    var pid: Int32
    var startedAt: String

    enum CodingKeys: String, CodingKey {
        case owner
        case pid
        case startedAt = "started_at"
    }
}

/// Claims cron ownership for the Swift mac app; Python app should respect this file.
public enum ScheduledTaskSchedulerOwnership {
    public static let swiftOwnerName = "grizzyclaw-mac"

    public static func claim() {
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            let file = SchedulerOwnerFile(
                owner: swiftOwnerName,
                pid: ProcessInfo.processInfo.processIdentifier,
                startedAt: isoNow()
            )
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(file)
            try data.write(to: GrizzyClawPaths.schedulerOwnerJSON, options: .atomic)
        } catch {
            GrizzyClawLog.error("scheduler owner claim failed: \(error.localizedDescription)")
        }
    }

    public static func release() {
        let url = GrizzyClawPaths.schedulerOwnerJSON
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(SchedulerOwnerFile.self, from: data),
              file.owner == swiftOwnerName,
              file.pid == ProcessInfo.processInfo.processIdentifier
        else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Returns false when another live process owns the scheduler.
    public static func canExecute() -> Bool {
        let url = GrizzyClawPaths.schedulerOwnerJSON
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(SchedulerOwnerFile.self, from: data)
        else { return true }
        if file.owner == swiftOwnerName, file.pid == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        if isProcessAlive(pid: file.pid) {
            GrizzyClawLog.error("scheduler blocked: owner \(file.owner) pid \(file.pid) still running")
            return false
        }
        return true
    }

    private static func isProcessAlive(pid: Int32) -> Bool {
        kill(pid, 0) == 0
    }

    private static func isoNow() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: Date())
    }
}
