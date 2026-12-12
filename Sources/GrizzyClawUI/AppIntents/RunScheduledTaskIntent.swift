import AppIntents
import GrizzyClawCore

/// Trigger a GrizzyClaw scheduled task immediately.
struct RunScheduledTaskIntent: AppIntent {
    nonisolated(unsafe) static var title: LocalizedStringResource = "Run GrizzyClaw Scheduled Task"
    nonisolated(unsafe) static var description = IntentDescription("Trigger a scheduled task to run immediately, outside its normal cron schedule.")

    @Parameter(title: "Task")
    var task: ScheduledTaskEntity

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let tasks = (try? ScheduledTasksPersistence.load()) ?? []
        guard let record = tasks.first(where: { $0.taskId == task.id }) else {
            return .result(value: "Task not found: \(task.name)")
        }

        // Use the task's workspace, falling back to the active workspace.
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        let workspaceId = record.workspaceId ?? index.activeWorkspaceId ?? index.workspaces.first?.id ?? "default"

        let executor = GatewaySessionAgentExecutor()
        let reply = try await executor.handleSessionsSend(
            sessionId: workspaceId,
            userId: "scheduled_\(record.taskId)",
            message: record.message
        )

        return .result(value: reply)
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Run \(\.$task)")
    }
}
