import Foundation

/// Executes one scheduled task (agent turn + optional MCP post-action). Implemented in GrizzyClawUI.
public protocol ScheduledTaskRunning: Sendable {
    @MainActor func runScheduledTask(_ task: ScheduledTaskRecord, workspaceId: String) async throws -> String
}
