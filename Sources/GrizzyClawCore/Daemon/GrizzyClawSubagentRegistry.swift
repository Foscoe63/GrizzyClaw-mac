import Foundation

/// In-memory sub-agent run registry for native daemon gateway parity.
public actor GrizzyClawSubagentRegistry {
    public static let shared = GrizzyClawSubagentRegistry()

    public enum RunStatus: String, Codable, Sendable {
        case active
        case completed
        case killed
        case failed
    }

    public struct Run: Sendable, Equatable {
        public let id: String
        public let workspaceId: String
        public var title: String
        public var status: RunStatus
        public var line: String
        public let startedAt: Date
        public var completedAt: Date?
    }

    private var runs: [String: Run] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private var executor: (any GatewaySessionSendExecuting)?

    private init() {}

    public func setExecutor(_ executor: (any GatewaySessionSendExecuting)?) {
        self.executor = executor
    }

    /// Schedules a background run and returns its id immediately (for sync tool handlers).
    public nonisolated func scheduleSpawn(
        workspaceId: String,
        prompt: String,
        title: String? = nil,
        mode: String? = nil
    ) -> String {
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        Task {
            await self.registerAndExecute(
                id: id,
                workspaceId: workspaceId,
                prompt: prompt,
                title: title,
                mode: mode
            )
        }
        return id
    }

    /// Starts a background sub-agent run and returns its id immediately.
    @discardableResult
    public func spawn(
        workspaceId: String,
        prompt: String,
        title: String? = nil,
        mode: String? = nil
    ) async -> String {
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        await registerAndExecute(id: id, workspaceId: workspaceId, prompt: prompt, title: title, mode: mode)
        return id
    }

    private func registerAndExecute(
        id: String,
        workspaceId: String,
        prompt: String,
        title: String?,
        mode: String?
    ) async {
        let label = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? String(prompt.prefix(48))
        let modeSuffix = (mode?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : " · \($0)" } ?? ""
        let line = "\(id) · \(workspaceId) · \(label)\(modeSuffix) — running"
        let run = Run(
            id: id,
            workspaceId: workspaceId,
            title: label,
            status: .active,
            line: line,
            startedAt: Date(),
            completedAt: nil
        )
        runs[id] = run
        GrizzyClawSwarmActivityStore.appendLine("SPAWN_SUBAGENT \(id) @ \(workspaceId): \(label)")

        let exec = executor
        let task = Task {
            await self.executeRun(id: id, workspaceId: workspaceId, prompt: prompt, executor: exec)
        }
        tasks[id] = task
    }

    public func cancelAllActive() {
        for id in Array(tasks.keys) {
            _ = kill(runId: id)
        }
    }

    public func kill(runId: String) -> Bool {
        let trimmed = runId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var run = runs[trimmed], run.status == .active else { return false }
        tasks[trimmed]?.cancel()
        tasks[trimmed] = nil
        run.status = .killed
        run.completedAt = Date()
        run.line = run.line.replacingOccurrences(of: "— running", with: "— cancelled")
        runs[trimmed] = run
        GrizzyClawSwarmActivityStore.appendLine("KILL subagent \(trimmed)")
        return true
    }

    public struct GatewayState: Sendable {
        public let registryAvailable: Bool
        public let specialistAvailability: String
        public let activeLines: [String]
        public let completedLines: [String]
        public let activeRunIds: [String]
        public let debugLine: String

        public var asDictionary: [String: Any] {
            [
                "type": "subagents_state",
                "registry_available": registryAvailable,
                "specialist_availability": specialistAvailability,
                "active_lines": activeLines,
                "completed_lines": completedLines,
                "active_run_ids": activeRunIds,
                "debug_line": debugLine,
            ]
        }
    }

    public func gatewayState() -> GatewayState {
        let active = runs.values.filter { $0.status == .active }.sorted { $0.startedAt < $1.startedAt }
        let completed = runs.values.filter { $0.status != .active }
            .sorted { ($0.completedAt ?? $0.startedAt) > ($1.completedAt ?? $1.startedAt) }
        return GatewayState(
            registryAvailable: executor != nil,
            specialistAvailability: Self.specialistAvailabilityLine(),
            activeLines: active.map(\.line),
            completedLines: Array(completed.prefix(30).map(\.line)),
            activeRunIds: active.map(\.id),
            debugLine: "Native Swift sub-agent registry · \(active.count) active, \(completed.count) completed"
        )
    }

    public func gatewayPayload() -> [String: Any] {
        gatewayState().asDictionary
    }

    private func executeRun(
        id: String,
        workspaceId: String,
        prompt: String,
        executor: (any GatewaySessionSendExecuting)?
    ) async {
        defer {
            tasks[id] = nil
        }
        guard let executor else {
            markFailed(id: id, message: "Agent executor not registered")
            return
        }
        if Task.isCancelled {
            return
        }
        do {
            let reply = try await executor.handleSessionsSend(
                sessionId: workspaceId,
                userId: "subagent_\(id)",
                message: prompt
            )
            if Task.isCancelled {
                return
            }
            markCompleted(id: id, replyPreview: reply)
        } catch is CancellationError {
            return
        } catch {
            markFailed(id: id, message: error.localizedDescription)
        }
    }

    private func markCompleted(id: String, replyPreview: String) {
        guard var run = runs[id], run.status == .active else { return }
        run.status = .completed
        run.completedAt = Date()
        let preview = replyPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = preview.isEmpty ? "done" : String(preview.prefix(80))
        run.line = run.line.replacingOccurrences(of: "— running", with: "— done: \(suffix)")
        runs[id] = run
        GrizzyClawSwarmActivityStore.appendLine("DONE subagent \(id)")
    }

    private func markFailed(id: String, message: String) {
        guard var run = runs[id], run.status == .active else { return }
        run.status = .failed
        run.completedAt = Date()
        run.line = run.line.replacingOccurrences(of: "— running", with: "— failed: \(String(message.prefix(80)))")
        runs[id] = run
    }

    private static func specialistAvailabilityLine() -> String {
        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON) else {
            return "Specialist availability: — (no workspaces file)"
        }
        let enabled = index.workspaces.filter { $0.config?.bool(forKey: "subagents_enabled") == true }.count
        let specialists = index.workspaces.filter {
            ($0.config?.string(forKey: "swarm_role") ?? "").hasPrefix("specialist_")
        }.count
        if enabled == 0 {
            return "Specialist availability: sub-agents disabled (enable in Workspaces → Edit)"
        }
        return "Specialist availability: \(specialists) specialist workspace(s), \(enabled) with sub-agents enabled"
    }
}
