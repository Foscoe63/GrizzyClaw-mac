import Foundation
import SwifCron

/// Next fire time for standard 5-field cron strings (same format as Python `croniter` + `SchedulerDialog`).
/// Hour and minute are interpreted in the given time zone (defaults to the Mac's current time zone).
public enum CronNextRun {
    /// Returns the next scheduled instant strictly after `from`, or `nil` if the expression is invalid.
    public static func nextDate(
        cron: String,
        from: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Date? {
        let trimmed = cron.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            let c = try SwifCron(trimmed)
            let pseudoFrom = mapLocalWallTimeToPseudoUTC(from, timeZone: timeZone)
            let nextPseudo = try c.next(from: pseudoFrom)
            return mapPseudoUTCToLocalWallTime(nextPseudo, timeZone: timeZone)
        } catch {
            return nil
        }
    }

    /// Latest cron fire at or before `through` that is still after `since` (poll window), or `nil`.
    /// Unlike a single `nextDate` call, this still returns tonight's 23:30 when the poll happens at 23:30:05.
    public static func latestDueDate(
        cron: String,
        since windowStart: Date,
        through now: Date,
        timeZone: TimeZone = .current
    ) -> Date? {
        guard now >= windowStart else { return nil }
        var cursor = windowStart.addingTimeInterval(-1)
        var latest: Date?
        for _ in 0..<512 {
            guard let next = nextDate(cron: cron, from: cursor, timeZone: timeZone) else { break }
            if next > now { break }
            latest = next
            if next <= cursor { break }
            cursor = next
        }
        return latest
    }

    /// SwifCron evaluates in UTC; map local wall-clock components into pseudo-UTC for evaluation.
    static func mapLocalWallTimeToPseudoUTC(_ date: Date, timeZone: TimeZone) -> Date {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let comps = local.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        var pseudo = Calendar(identifier: .gregorian)
        pseudo.timeZone = TimeZone(secondsFromGMT: 0)!
        return pseudo.date(from: comps) ?? date
    }

    /// Convert pseudo-UTC result back to a real instant in `timeZone`.
    static func mapPseudoUTCToLocalWallTime(_ date: Date, timeZone: TimeZone) -> Date {
        var pseudo = Calendar(identifier: .gregorian)
        pseudo.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = pseudo.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        return local.date(from: comps) ?? date
    }
}
