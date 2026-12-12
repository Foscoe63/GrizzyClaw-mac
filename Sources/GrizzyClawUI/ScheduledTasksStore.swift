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
        // Notifications may originate on background actors (MCP tools, scheduled task finish).
        // receive(on:) before sink keeps @MainActor closures off background Combine delivery.
        NotificationCenter.default.publisher(for: .grizzyClawScheduledTasksDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reload()
                Task { await GrizzyClawScheduledTaskService.shared.wakePollLoop() }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .grizzyClawScheduledTasksDisabledDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reloadDisabledFromDisk()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .grizzyClawScheduledTaskDidRun)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshLastRuns()
            }
            .store(in: &cancellables)

        reload()
    }

    public func reload() {
        loadError = nil
        saveError = nil
        do {
            try GrizzyClawPaths.ensureUserDataDirectoryExists()
            tasks = try ScheduledTasksRepository.load()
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
        Task {
            let runs = await Task.detached(priority: .utility) {
                ScheduledRunHistory.lastRuns()
            }.value
            lastRuns = runs
        }
    }

    private func persistDisabled() {
        do {
            try ScheduledTasksDisabledPersistence.save(disabledTaskIds)
        } catch {
            GrizzyClawLog.error("scheduled_tasks_disabled save failed: \(error.localizedDescription)")
        }
    }

    @discardableResult
    public func createTask(
        name: String,
        cron: String,
        message: String,
        mcpPostAction: MCPPostActionRecord?,
        workspaceId: String? = nil
    ) throws -> ScheduledTaskRecord {
        saveError = nil
        let record = try ScheduledTasksRepository.create(
            name: name,
            cron: cron,
            message: message,
            mcpPostAction: mcpPostAction,
            workspaceId: workspaceId
        )
        reload()
        return record
    }

    @discardableResult
    public func updateTask(
        taskId: String,
        name: String,
        cron: String,
        message: String,
        mcpPostAction: MCPPostActionRecord?,
        workspaceId: String? = nil
    ) throws -> ScheduledTaskRecord {
        saveError = nil
        do {
            let record = try ScheduledTasksRepository.update(
                taskId: taskId,
                name: name,
                cron: cron,
                message: message,
                mcpPostAction: mcpPostAction,
                workspaceId: workspaceId
            )
            reload()
            return record
        } catch {
            saveError = error.localizedDescription
            throw error
        }
    }

    public func deleteTask(taskId: String) throws {
        saveError = nil
        do {
            try ScheduledTasksRepository.delete(taskId: taskId)
            disabledTaskIds.remove(taskId)
            persistDisabled()
            reload()
        } catch {
            saveError = error.localizedDescription
            throw error
        }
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
            await GrizzyClawScheduledTaskService.shared.wakePollLoop()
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
