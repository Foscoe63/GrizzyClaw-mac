import Foundation

public enum GrizzyClawScheduledTaskError: LocalizedError, Sendable {
    case taskNotFound(String)
    case taskDisabled(String)
    case taskAlreadyRunning(String)
    case runnerNotRegistered
    case noWorkspaceConfigured
    case schedulerOwnedByOtherProcess
    case timedOut(seconds: Int)

    public var errorDescription: String? {
        switch self {
        case .taskNotFound(let id):
            return "Scheduled task not found: \(id)"
        case .taskDisabled(let id):
            return "Scheduled task is disabled: \(id)"
        case .taskAlreadyRunning(let id):
            return "Scheduled task is already running: \(id)"
        case .runnerNotRegistered:
            return "Scheduled task runner is not registered (restart GrizzyClaw)"
        case .noWorkspaceConfigured:
            return "No workspace configured for scheduled tasks"
        case .schedulerOwnedByOtherProcess:
            return "Another process owns the GrizzyClaw scheduler"
        case .timedOut(let seconds):
            return """
            Scheduled task timed out after \(seconds) seconds. \
            Complex jobs (many tool rounds or a large local model) often need more time — \
            raise scheduled_task_run_timeout_seconds in ~/.grizzyclaw/config.yaml. \
            Confirm the workspace LLM provider responds (Preferences → LLM / Test connection).
            """
        }
    }
}

/// Native cron scheduler: loads `scheduled_tasks.json` and runs tasks via ``ScheduledTaskRunning``.
public actor GrizzyClawScheduledTaskService {
    public static let shared = GrizzyClawScheduledTaskService()

    private var loopTask: Task<Void, Never>?
    private var runner: (any ScheduledTaskRunning)?
    private var lastPollTime = Date()
    private var lastFireAt: [String: Date] = [:]
    private var wakeContinuations: [CheckedContinuation<Void, Never>] = []
    /// Overrides `UserConfigLoader` timeout in unit tests.
    internal var runTimeoutOverride: Int?

    private init() {}

    public func setRunner(_ runner: (any ScheduledTaskRunning)?) {
        self.runner = runner
    }

    internal func setRunTimeoutOverrideForTesting(_ seconds: Int?) {
        runTimeoutOverride = seconds
    }

    public func start() {
        guard loopTask == nil else { return }
        ScheduledTaskSchedulerOwnership.claim()
        lastPollTime = Date()
        lastFireAt = ScheduledTaskLastFirePersistence.load()
        loopTask = Task {
            let disabled = ScheduledTasksDisabledPersistence.load()
            for id in disabled {
                await ScheduledTaskRuntimeState.shared.setEnabled(taskId: id, enabled: false)
            }
            await self.pollLoop()
        }
        GrizzyClawLog.info("native scheduled task service started (last-fire entries: \(lastFireAt.count))")
    }

    public func stop() {
        loopTask?.cancel()
        loopTask = nil
        ScheduledTaskSchedulerOwnership.release()
    }

    public func wakePollLoop() {
        let waits = wakeContinuations
        wakeContinuations.removeAll()
        for c in waits { c.resume() }
    }

    /// Runs a task immediately (Scheduler UI “Run now”, `grizzyclaw.run_scheduled_task`).
    @discardableResult
    public func runTaskNow(taskId: String) async throws -> String {
        let tasks = try ScheduledTasksRepository.load()
        guard let task = tasks.first(where: { $0.taskId == taskId }) else {
            throw GrizzyClawScheduledTaskError.taskNotFound(taskId)
        }
        return try await execute(task: task, firedAt: Date(), manual: true)
    }

    private func pollLoop() async {
        while !Task.isCancelled {
            do {
                try await pollOnce()
            } catch is CancellationError {
                break
            } catch {
                GrizzyClawLog.error("scheduled task poll failed: \(error.localizedDescription)")
            }
            let sleepSeconds = await nextSleepSeconds()
            await sleepInterruptible(seconds: sleepSeconds)
        }
    }

    private func nextSleepSeconds() async -> TimeInterval {
        let now = Date()
        guard let tasks = try? ScheduledTasksRepository.load() else { return 15 }
        var minInterval: TimeInterval = 15
        for task in tasks {
            guard await ScheduledTaskRuntimeState.shared.isEnabled(taskId: task.taskId) else { continue }
            guard let next = CronNextRun.nextDate(cron: task.cron, from: now) else { continue }
            let delta = next.timeIntervalSince(now)
            if delta > 0 {
                let sleepTarget = delta <= 120 ? min(delta, 15) : delta
                minInterval = min(minInterval, max(1, sleepTarget))
            } else {
                return 1
            }
        }
        return min(minInterval, 3600)
    }

    private func sleepInterruptible(seconds: TimeInterval) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            wakeContinuations.append(cont)
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                resumeOneSleeper()
            }
        }
    }

    private func resumeOneSleeper() {
        guard let c = wakeContinuations.first else { return }
        wakeContinuations.removeFirst()
        c.resume()
    }

    private func pollOnce() async throws {
        guard ScheduledTaskSchedulerOwnership.canExecute() else { return }

        let now = Date()
        let tasks = try ScheduledTasksRepository.load()
        await ScheduledTaskRuntimeState.shared.pruneDisabled(knownTaskIds: Set(tasks.map(\.taskId)))

        for task in tasks {
            if Task.isCancelled { break }
            guard await ScheduledTaskRuntimeState.shared.isEnabled(taskId: task.taskId) else { continue }
            guard let fireAt = dueFireDate(cron: task.cron, windowStart: lastPollTime, now: now) else { continue }
            let last = lastFireAt[task.taskId] ?? .distantPast
            guard fireAt > last else { continue }
            GrizzyClawLog.info("scheduled cron due: \(task.name) (\(task.taskId)) fireAt=\(Self.isoTimestamp(fireAt))")
            do {
                _ = try await execute(task: task, firedAt: fireAt, manual: false)
                lastFireAt[task.taskId] = fireAt
                ScheduledTaskLastFirePersistence.save(lastFireAt)
            } catch GrizzyClawScheduledTaskError.taskAlreadyRunning {
                GrizzyClawLog.info("scheduled cron skipped (already running): \(task.taskId)")
                continue
            } catch {
                GrizzyClawLog.error("scheduled task \(task.taskId) failed: \(error.localizedDescription)")
            }
        }
        lastPollTime = now
    }

    private func dueFireDate(cron: String, windowStart: Date, now: Date) -> Date? {
        CronNextRun.latestDueDate(cron: cron, since: windowStart, through: now)
    }

    private func execute(task: ScheduledTaskRecord, firedAt: Date, manual: Bool) async throws -> String {
        guard ScheduledTaskSchedulerOwnership.canExecute() else {
            throw GrizzyClawScheduledTaskError.schedulerOwnedByOtherProcess
        }
        guard await ScheduledTaskRuntimeState.shared.isEnabled(taskId: task.taskId) else {
            throw GrizzyClawScheduledTaskError.taskDisabled(task.taskId)
        }
        guard await ScheduledTaskRuntimeState.shared.beginRun(taskId: task.taskId) else {
            throw GrizzyClawScheduledTaskError.taskAlreadyRunning(task.taskId)
        }

        let startedAt = Date()
        let startedAtISO = Self.isoTimestamp(startedAt)

        func finishRun(
            workspaceId: String,
            status: String,
            error: String?,
            result: String
        ) async {
            await ScheduledTaskRuntimeState.shared.endRun(taskId: task.taskId)
            ScheduledRunHistory.append(
                ScheduledRunRecord(
                    taskId: task.taskId,
                    taskName: task.name,
                    workspaceId: workspaceId,
                    manual: manual,
                    startedAt: startedAtISO,
                    finishedAt: Self.isoTimestamp(Date()),
                    status: status,
                    error: error,
                    resultSnippet: result.isEmpty ? nil : String(result.prefix(240))
                )
            )
        }

        do {
            guard let runner else {
                let message = GrizzyClawScheduledTaskError.runnerNotRegistered.localizedDescription
                await finishRun(workspaceId: "", status: "error", error: message, result: "")
                throw GrizzyClawScheduledTaskError.runnerNotRegistered
            }
            guard let resolvedWorkspace = Self.resolveWorkspaceId(for: task) else {
                let message = GrizzyClawScheduledTaskError.noWorkspaceConfigured.localizedDescription
                await finishRun(workspaceId: "", status: "error", error: message, result: "")
                throw GrizzyClawScheduledTaskError.noWorkspaceConfigured
            }

            let label = manual ? "RUN_NOW" : "CRON"
            GrizzyClawSwarmActivityStore.appendLine(
                "[scheduled:\(label)] \(task.name) (\(task.taskId)) @ \(resolvedWorkspace)"
            )

            let timeout: Int
            if let override = runTimeoutOverride {
                timeout = override
            } else {
                let user = try UserConfigLoader.loadUserConfigIfPresent()
                timeout = user.scheduledTaskRunTimeoutSeconds
            }

            let resultText = try await GrizzyAsyncTimeout.run(
                seconds: TimeInterval(timeout),
                timeoutError: GrizzyAsyncTimeout.GrizzyAsyncTimeoutError.timedOut(seconds: timeout)
            ) {
                try await runner.runScheduledTask(task, workspaceId: resolvedWorkspace)
            }

            GrizzyClawSwarmActivityStore.appendLine(
                "[scheduled:\(label)] done \(task.taskId): \(String(resultText.prefix(160)))"
            )
            _ = firedAt
            await finishRun(
                workspaceId: resolvedWorkspace,
                status: "ok",
                error: nil,
                result: resultText
            )
            return resultText
        } catch let err as GrizzyAsyncTimeout.GrizzyAsyncTimeoutError {
            if case .timedOut(let seconds) = err {
                GrizzyClawLog.error("scheduled task \(task.taskId) timed out after \(seconds)s")
                let ws = Self.resolveWorkspaceId(for: task) ?? ""
                await finishRun(workspaceId: ws, status: "timeout", error: err.localizedDescription, result: "")
                throw GrizzyClawScheduledTaskError.timedOut(seconds: seconds)
            }
            let ws = Self.resolveWorkspaceId(for: task) ?? ""
            await finishRun(workspaceId: ws, status: "error", error: err.localizedDescription, result: "")
            throw err
        } catch {
            let ws = Self.resolveWorkspaceId(for: task) ?? ""
            await finishRun(workspaceId: ws, status: "error", error: error.localizedDescription, result: "")
            throw error
        }
    }

    private static func resolveWorkspaceId(for task: ScheduledTaskRecord) -> String? {
        if let wid = task.workspaceId?.trimmingCharacters(in: .whitespacesAndNewlines), !wid.isEmpty {
            return wid
        }
        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON) else {
            return nil
        }
        return index.activeWorkspaceId ?? index.workspaces.first?.id
    }

    private static func isoTimestamp(_ date: Date = Date()) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }
}
