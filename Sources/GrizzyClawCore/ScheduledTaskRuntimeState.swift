import Foundation

/// In-memory schedule enablement and run guards (Python `CronScheduler` disable + overlap semantics).
public actor ScheduledTaskRuntimeState {
    public static let shared = ScheduledTaskRuntimeState()

    private var disabledTaskIds: Set<String> = []
    private var inFlightTaskIds: Set<String> = []

    private init() {}

    public func setEnabled(taskId: String, enabled: Bool) {
        if enabled {
            disabledTaskIds.remove(taskId)
        } else {
            disabledTaskIds.insert(taskId)
        }
    }

    public func isEnabled(taskId: String) -> Bool {
        !disabledTaskIds.contains(taskId)
    }

    /// Returns false when the task is already running.
    public func beginRun(taskId: String) -> Bool {
        guard !inFlightTaskIds.contains(taskId) else { return false }
        inFlightTaskIds.insert(taskId)
        return true
    }

    public func endRun(taskId: String) {
        inFlightTaskIds.remove(taskId)
    }

    public func isInFlight(taskId: String) -> Bool {
        inFlightTaskIds.contains(taskId)
    }

    public func pruneDisabled(knownTaskIds: Set<String>) {
        disabledTaskIds = disabledTaskIds.intersection(knownTaskIds)
    }
}
