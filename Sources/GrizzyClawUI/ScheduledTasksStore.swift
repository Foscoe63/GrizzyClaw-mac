import Combine
import Foundation
import GrizzyClawCore
import SwiftUI

/// Loads and mutates `~/.grizzyclaw/scheduled_tasks.json`. Native ``GrizzyClawScheduledTaskService`` executes tasks on cron.
@MainActor
public final class ScheduledTasksStore: ObservableObject {
    @Published public private(set) var tasks: [ScheduledTaskRecord] = []
    @Published public private(set) var disabledTaskIds: Set<String> = []
    @Published public private(set) var lastRuns: [String: ScheduledRunRecord] = [:]
    @Published public private(set) var loadError: String?
    @Published public private(set) var saveError: String?

    private var cancellables = Set<AnyCancellable>()

    public init() {
        NotificationCenter.default.publisher(for: .grizzyClawScheduledTasksDidChange)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.reload()
                    Task { await GrizzyClawScheduledTaskService.shared.wakePollLoop() }
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .grizzyClawScheduledTasksDisabledDidChange)
            .sink { [weak self] _ in
                Task { @MainActor in self?.reloadDisabledFromDisk() }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .grizzyClawScheduledTaskDidRun)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshLastRuns() }
            }
            .store(in: &cancellables)
    }

    public func reload() {
        loadError = nil
        saveError = nil
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            tasks = try ScheduledTasksPersistence.load()
            reloadDisabledFromDisk()
            refreshLastRuns()
            let known = Set(tasks.map(\.taskId))
            Task {
                await ScheduledTaskRuntimeState.shared.pruneDisabled(knownTaskIds: known)
            }
            syncRuntimeScheduleState()
        } catch {
            loadError = error.localizedDescription
            tasks = []
            GrizzyClawLog.error("scheduled_tasks load failed: \(error.localizedDescription)")
        }
    }

    private func reloadDisabledFromDisk() {
        disabledTaskIds = ScheduledTasksDisabledPersistence.load()
            .intersection(Set(tasks.map(\.taskId)))
    }

    public func refreshLastRuns() {
        lastRuns = ScheduledRunHistory.lastRuns()
    }

    private func persistDisabled() {
        do {
            try ScheduledTasksDisabledPersistence.save(disabledTaskIds)
        } catch {
            GrizzyClawLog.error("scheduled_tasks_disabled save failed: \(error.localizedDescription)")
        }
    }

    private func persist() throws {
        saveError = nil
        try ScheduledTasksPersistence.save(tasks)
    }

    public func createTask(
        name: String,
        cron: String,
        message: String,
        mcpPostAction: MCPPostActionRecord?,
        workspaceId: String? = nil
    ) throws {
        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
        let taskId = "task_\(suffix)"
        let rec = ScheduledTaskRecord(
            taskId: taskId,
            userId: "gui_user",
            name: name,
            cron: cron,
            message: message,
            mcpPostAction: mcpPostAction,
            workspaceId: workspaceId
        )
        tasks.append(rec)
        try persist()
    }

    public func updateTask(
        taskId: String,
        name: String,
        cron: String,
        message: String,
        mcpPostAction: MCPPostActionRecord?,
        workspaceId: String? = nil
    ) throws {
        guard let i = tasks.firstIndex(where: { $0.taskId == taskId }) else { return }
        tasks[i].name = name
        tasks[i].cron = cron
        tasks[i].message = message
        tasks[i].mcpPostAction = mcpPostAction
        tasks[i].workspaceId = workspaceId
        try persist()
    }

    public func deleteTask(taskId: String) throws {
        tasks.removeAll { $0.taskId == taskId }
        disabledTaskIds.remove(taskId)
        persistDisabled()
        try persist()
    }

    public func setScheduleEnabled(taskId: String, enabled: Bool) {
        if enabled {
            disabledTaskIds.remove(taskId)
        } else {
            disabledTaskIds.insert(taskId)
        }
        persistDisabled()
        Task {
            await ScheduledTaskRuntimeState.shared.setEnabled(taskId: taskId, enabled: enabled)
        }
    }

    public func isEnabled(taskId: String) -> Bool {
        !disabledTaskIds.contains(taskId)
    }

    public func syncRuntimeScheduleState() {
        let disabled = disabledTaskIds
        let allIds = tasks.map(\.taskId)
        Task {
            for id in allIds {
                await ScheduledTaskRuntimeState.shared.setEnabled(taskId: id, enabled: !disabled.contains(id))
            }
        }
    }
}
