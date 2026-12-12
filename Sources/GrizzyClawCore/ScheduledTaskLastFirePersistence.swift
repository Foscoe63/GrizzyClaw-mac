import Foundation

/// Persists last cron fire instants so restarts do not re-run the same scheduled slot.
public enum ScheduledTaskLastFirePersistence {
    public static func load(from url: URL = GrizzyClawPaths.schedulerLastFireJSON) -> [String: Date] {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }

        var out: [String: Date] = [:]
        for (taskId, iso) in raw {
            if let date = parseISO(iso) {
                out[taskId] = date
            }
        }
        return out
    }

    public static func save(_ lastFireAt: [String: Date], to url: URL = GrizzyClawPaths.schedulerLastFireJSON) {
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            let payload = lastFireAt.mapValues { formatISO($0) }
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try enc.encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            GrizzyClawLog.error("scheduler last-fire save failed: \(error.localizedDescription)")
        }
    }

    private static func formatISO(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }

    private static func parseISO(_ iso: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: iso) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: iso)
    }
}
