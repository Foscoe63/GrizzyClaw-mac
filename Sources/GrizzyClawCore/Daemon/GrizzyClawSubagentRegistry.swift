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
        public var depth: Int
        public var parentRunId: String?
        public var replyText: String?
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
                mode: mode,
                depth: 1,
                parentRunId: nil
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
        await registerAndExecute(
            id: id,
            workspaceId: workspaceId,
            prompt: prompt,
            title: title,
            mode: mode,
            depth: 1,
            parentRunId: nil
        )
        return id
    }

    public func activeCount() -> Int {
        runs.values.filter { $0.status == .active }.count
    }

    /// Validates workspace limits, then starts a background run.
    public func trySpawn(
        workspaceId: String,
        prompt: String,
        title: String? = nil,
        mode: String? = nil,
        depth: Int = 1,
        parentRunId: String? = nil,
        requireSubagentsEnabled: Bool = true,
        timeoutSecondsOverride: Int? = nil
    ) async -> Result<String, SwarmSpawnFailure> {
        let wsId = workspaceId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wsId.isEmpty else { return .failure(.emptyWorkspace) }
        guard !trimmedPrompt.isEmpty else { return .failure(.emptyPrompt) }

        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON),
              let ws = index.workspaces.first(where: { $0.id == wsId })
        else {
            return .failure(.workspaceNotFound)
        }
        if requireSubagentsEnabled, ws.config?.bool(forKey: "subagents_enabled") != true {
            return .failure(.disabled)
        }
        let maxDepth = max(1, ws.config?.int(forKey: "subagents_max_depth") ?? 2)
        var resolvedDepth = max(1, depth)
        if let parentRunId, let parent = runs[parentRunId] {
            resolvedDepth = parent.depth + 1
        }
        if resolvedDepth > maxDepth {
            return .failure(.maxDepth(limit: maxDepth))
        }
        let maxChildren = max(1, ws.config?.int(forKey: "subagents_max_children") ?? 5)
        let activeForWorkspace = runs.values.filter { $0.workspaceId == wsId && $0.status == .active }.count
        if activeForWorkspace >= maxChildren {
            return .failure(.maxChildren(limit: maxChildren))
        }

        let id = String(UUID().uuidString.prefix(8)).lowercased()
        await registerAndExecute(
            id: id,
            workspaceId: wsId,
            prompt: trimmedPrompt,
            title: title,
            mode: mode,
            depth: resolvedDepth,
            parentRunId: parentRunId,
            timeoutSecondsOverride: timeoutSecondsOverride
        )
        return .success(id)
    }

    private func registerAndExecute(
        id: String,
        workspaceId: String,
        prompt: String,
        title: String?,
        mode: String?,
        depth: Int,
        parentRunId: String?,
        timeoutSecondsOverride: Int? = nil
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
            completedAt: nil,
            depth: depth,
            parentRunId: parentRunId,
            replyText: nil
        )
        runs[id] = run
        GrizzyClawSwarmActivityStore.appendLine("SPAWN_SUBAGENT \(id) @ \(workspaceId): \(label)")

        let exec = executor
        let timeoutSeconds = timeoutSecondsOverride.map { max(0, $0) }
            ?? workspaceTimeoutSeconds(workspaceId: workspaceId)
        let task = Task {
            await self.executeRun(
                id: id,
                workspaceId: workspaceId,
                prompt: prompt,
                executor: exec,
                timeoutSeconds: timeoutSeconds
            )
        }
        tasks[id] = task
    }

    private func workspaceTimeoutSeconds(workspaceId: String) -> Int {
        guard let index = try? WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON),
              let ws = index.workspaces.first(where: { $0.id == workspaceId })
        else { return 0 }
        return max(0, ws.config?.int(forKey: "subagents_run_timeout_seconds") ?? 0)
    }

    public func cancelAllActive() {
        for id in Array(tasks.keys) {
            _ = kill(runId: id)
        }
    }

    public func run(id: String) -> Run? {
        runs[id]
    }

    /// Waits until every run is no longer active, or `timeoutSeconds` elapses.
    public func waitForRuns(ids: [String], timeoutSeconds: TimeInterval) async -> [Run] {
        let unique = Array(Set(ids.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        let deadline = Date().addingTimeInterval(max(0.1, timeoutSeconds))
        while Date() < deadline {
            let snapshot = unique.compactMap { runs[$0] }
            if snapshot.count == unique.count, snapshot.allSatisfy({ $0.status != .active }) {
                return snapshot.sorted { $0.startedAt < $1.startedAt }
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return unique.compactMap { runs[$0] }.sorted { $0.startedAt < $1.startedAt }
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
        executor: (any GatewaySessionSendExecuting)?,
        timeoutSeconds: Int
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
            let reply: String
            if timeoutSeconds > 0 {
                reply = try await GrizzyAsyncTimeout.run(
                    seconds: TimeInterval(timeoutSeconds),
                    timeoutError: GrizzyAsyncTimeout.GrizzyAsyncTimeoutError.timedOut(seconds: timeoutSeconds)
                ) {
                    try await executor.handleSessionsSend(
                        sessionId: workspaceId,
                        userId: "subagent_\(id)",
                        message: prompt
                    )
                }
            } else {
                reply = try await executor.handleSessionsSend(
                    sessionId: workspaceId,
                    userId: "subagent_\(id)",
                    message: prompt
                )
            }
            if Task.isCancelled {
                return
            }
            markCompleted(id: id, replyPreview: reply)
        } catch is CancellationError {
            return
        } catch let err as GrizzyAsyncTimeout.GrizzyAsyncTimeoutError {
            markFailed(id: id, message: err.localizedDescription)
        } catch {
            markFailed(id: id, message: error.localizedDescription)
        }
    }

    private func markCompleted(id: String, replyPreview: String) {
        guard var run = runs[id], run.status == .active else { return }
        run.status = .completed
        run.completedAt = Date()
        let preview = replyPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        run.replyText = preview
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
