import Foundation
import GrizzyClawAgent
import GrizzyClawCore

/// Runs scheduled task messages through the headless agent and optional MCP post-actions.
public struct ScheduledTaskRunner: ScheduledTaskRunning {
    private let executor: GatewaySessionAgentExecutor

    public init(executor: GatewaySessionAgentExecutor) {
        self.executor = executor
    }

    @MainActor
    public func runScheduledTask(_ task: ScheduledTaskRecord, workspaceId: String) async throws -> String {
        let user = try UserConfigLoader.loadUserConfigIfPresent()
        let secrets = (try? UserConfigLoader.loadSecretsWithKeychain()) ?? .empty
        let routing = (try? UserConfigLoader.loadRoutingExtras()) ?? .default
        let index = try WorkspaceIndexLoader.load(from: GrizzyClawPaths.workspacesJSON)
        guard let ws = index.workspaces.first(where: { $0.id == workspaceId }) else {
            throw GrizzyClawScheduledTaskError.noWorkspaceConfigured
        }

        let scheduledSuffix = ScheduledTaskPromptAugmentor.suffix()
        let result = try await AgentTurnExecutor.runTurn(
            sessionId: workspaceId,
            userId: task.userId,
            userMessage: task.message,
            userSnap: user,
            routing: routing,
            secrets: secrets,
            workspace: ws,
            options: AgentTurnOptions(
                maxToolRounds: 5,
                extraSystemPromptSuffix: scheduledSuffix,
                toolGating: GrizzyClawAgentRuntime.sharedToolGating
            )
        )

        if let action = task.mcpPostAction {
            try await Self.runPostAction(
                action,
                task: task,
                result: result,
                workspaceId: workspaceId,
                mcpServersFile: user.mcpServersFile
            )
        }

        return result
    }

    @MainActor
    private static func runPostAction(
        _ action: MCPPostActionRecord,
        task: ScheduledTaskRecord,
        result: String,
        workspaceId: String,
        mcpServersFile: String
    ) async throws {
        let context = ScheduledTaskTemplateContext(
            taskName: task.name,
            message: task.message,
            result: result
        )
        let args = ScheduledTaskPostActionTemplates.substituteArguments(action.arguments, context: context)
        let mcp = action.mcp.trimmingCharacters(in: .whitespacesAndNewlines)
        let tool = action.tool.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mcp.isEmpty, !tool.isEmpty else { return }

        if mcp == "grizzyclaw" {
            let user = try UserConfigLoader.loadUserConfigIfPresent()
            _ = GrizzyClawInternalToolStubs.result(
                tool: tool,
                arguments: args,
                workspaceId: workspaceId,
                config: user
            )
            return
        }

        _ = try await MCPToolCaller.call(
            mcpServersFile: mcpServersFile,
            mcpServer: mcp,
            tool: tool,
            arguments: args
        )
    }
}
