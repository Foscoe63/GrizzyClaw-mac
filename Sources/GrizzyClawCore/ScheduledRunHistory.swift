import Foundation

public extension Notification.Name {
    static let grizzyClawScheduledTaskDidRun = Notification.Name("GrizzyClawScheduledTaskDidRun")
}

public struct ScheduledRunRecord: Codable, Equatable, Sendable {
    public var taskId: String
    public var taskName: String
    public var workspaceId: String
    public var manual: Bool
    public var startedAt: String
    public var finishedAt: String
    public var status: String
    public var error: String?
    public var resultSnippet: String?

    enum CodingKeys: String, CodingKey {
        case taskId = "task_id"
        case taskName = "task_name"
        case workspaceId = "workspace_id"
        case manual
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case status
        case error
        case resultSnippet = "result_snippet"
    }
}

/// Append-only run log under `~/.grizzyclaw/scheduled_runs/` (JSONL per day).
public enum ScheduledRunHistory {
    private static let maxRunsPerTaskQuery = 200

    public static func append(_ record: ScheduledRunRecord) {
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            let dir = GrizzyClawPaths.scheduledRunsDirectory
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let day = String(record.startedAt.prefix(10))
            let file = dir.appendingPathComponent("\(day).jsonl")
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            let line = (try enc.encode(record)) + Data([0x0A])
            if FileManager.default.fileExists(atPath: file.path) {
                let handle = try FileHandle(forWritingTo: file)
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
                try handle.close()
            } else {
                try line.write(to: file)
            }
            NotificationCenter.default.post(
                name: .grizzyClawScheduledTaskDidRun,
                object: nil,
                userInfo: [
                    "task_id": record.taskId,
                    "status": record.status,
                    "task_name": record.taskName,
                ]
            )
        } catch {
            GrizzyClawLog.error("scheduled run history append failed: \(error.localizedDescription)")
        }
    }

    public static func lastRun(forTaskId taskId: String) -> ScheduledRunRecord? {
        lastRuns(limitPerTask: 1)[taskId]
    }

    /// Most recent run per task id (scans recent JSONL files newest-first).
    public static func lastRuns(limitPerTask: Int = 1) -> [String: ScheduledRunRecord] {
        let dir = GrizzyClawPaths.scheduledRunsDirectory
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
            return [:]
        }
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return [:] }

        let sorted = files
            .filter { $0.pathExtension == "jsonl" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }

        var byTask: [String: ScheduledRunRecord] = [:]
        let decoder = JSONDecoder()
        for file in sorted {
            guard let data = try? Data(contentsOf: file),
                  let text = String(data: data, encoding: .utf8)
            else { continue }
            for line in text.split(separator: "\n", omittingEmptySubsequences: true).reversed() {
                guard let row = try? decoder.decode(ScheduledRunRecord.self, from: Data(line.utf8)) else { continue }
                if byTask[row.taskId] == nil {
                    byTask[row.taskId] = row
                }
                if byTask.count >= maxRunsPerTaskQuery { break }
            }
        }
        return byTask
    }
}
