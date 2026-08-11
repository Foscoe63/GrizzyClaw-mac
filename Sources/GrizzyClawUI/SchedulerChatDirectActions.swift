import Foundation
import GrizzyClawAgent
import GrizzyClawCore

/// Runs scheduler tools directly when chat intent is clear — local models often emit empty `<tool_call>` tags instead of TOOL_CALL JSON.
@MainActor
enum SchedulerChatDirectActions {
    static func shouldHandleRun(userMessage: String) -> Bool {
        let lower = userMessage.lowercased()
        let needles = [
            "run the scheduled task",
            "run scheduled task",
            "run the scheduler",
            "run scheduler task",
            "execute scheduled task",
            "trigger scheduled task",
            "fire scheduled task",
            "run scheduled tasks",
            "execute the scheduled task",
        ]
        return needles.contains { lower.contains($0) }
    }

    static func shouldHandleDelete(userMessage: String) -> Bool {
        if shouldHandleRun(userMessage: userMessage) { return false }
        let lower = userMessage.lowercased()
        let needles = [
            "delete all scheduled",
            "delete the scheduled task",
            "delete scheduled task",
            "delete scheduled tasks",
            "deleted the scheduled",
            "haven't you deleted",
            "remove all scheduled",
            "remove scheduled task",
            "remove scheduled tasks",
            "clear scheduled task",
            "clear scheduled tasks",
            "clear the scheduler",
            "remove from scheduler",
            "delete from scheduler",
            "still listed in the scheduler",
            "still in the scheduler",
        ]
        return needles.contains { lower.contains($0) }
    }

    static func shouldInferDeleteFromAssistant(_ assistantText: String, userMessage: String) -> Bool {
        if shouldHandleDelete(userMessage: userMessage) { return true }
        let a = assistantText.lowercased()
        return a.contains("delete_scheduled_task")
            || a.contains("delete_all_scheduled_tasks")
            || a.contains("delete them all")
            || a.contains("delete each task")
            || (a.contains("delete") && a.contains("scheduled task"))
    }

    static func shouldInferFromAssistant(_ assistantText: String, userMessage: String) -> Bool {
        if shouldHandleRun(userMessage: userMessage) { return true }
        if shouldInferDeleteFromAssistant(assistantText, userMessage: userMessage) { return true }
        let a = assistantText.lowercased()
        if ToolCallCommandParsing.looksLikeToolCallAttempt(in: assistantText), a.isEmpty { return false }
        return a.contains("list scheduled task")
            || a.contains("scheduled task id")
            || a.contains("task_id")
            || a.contains("identify the correct task")
            || a.contains("delete_scheduled_task")
            || a.contains("delete all scheduled")
            || a.contains("delete them all")
            || a.contains("delete each task")
    }

    /// Lists and runs matching scheduled tasks; returns synthetic tool transcript text, or nil if not applicable.
    static func executeIfNeeded(
        userMessage: String,
        assistantText: String? = nil,
        sessionId: String,
        config: UserConfigSnapshot
    ) async -> String? {
        if shouldHandleDelete(userMessage: userMessage)
            || (assistantText.map { shouldInferDeleteFromAssistant($0, userMessage: userMessage) } ?? false)
        {
            return executeDelete(userMessage: userMessage, sessionId: sessionId, config: config)
        }

        let infer = shouldHandleRun(userMessage: userMessage)
            || (assistantText.map { shouldInferFromAssistant($0, userMessage: userMessage) } ?? false)
        guard infer else { return nil }

        return await executeRun(userMessage: userMessage, sessionId: sessionId, config: config)
    }

    private static func executeDelete(
        userMessage: String,
        sessionId: String,
        config: UserConfigSnapshot
    ) -> String {
        var parts: [String] = []

        let listOut = GrizzyClawInternalToolStubs.result(
            tool: "list_scheduled_tasks",
            arguments: [:],
            workspaceId: sessionId,
            config: config
        )
        parts.append("[Tool result grizzyclaw.list_scheduled_tasks]\n\(listOut)")

        let tasks: [ScheduledTaskRecord]
        do {
            tasks = try ScheduledTasksRepository.load()
        } catch {
            parts.append(
                "[Tool error grizzyclaw.delete_all_scheduled_tasks]\n"
                    + ToolEnvelope.failure(
                        tool: "grizzyclaw.delete_all_scheduled_tasks",
                        kind: "load_failed",
                        message: error.localizedDescription
                    )
            )
            return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
        }

        guard !tasks.isEmpty else {
            parts.append(
                "[Tool result grizzyclaw.delete_all_scheduled_tasks]\n"
                    + ToolEnvelope.success(
                        tool: "grizzyclaw.delete_all_scheduled_tasks",
                        result: ["deleted_count": 0, "note": "No scheduled tasks to delete."]
                    )
            )
            return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
        }

        let lower = userMessage.lowercased()
        let deleteAll = lower.contains("all ")
            || lower.contains("all scheduled")
            || lower.contains("every scheduled")
            || lower.contains("clear scheduled")
            || lower.contains("clear the scheduler")
            || lower.contains("scheduled tasks")
            || lower.contains("delete them")
            || tasks.count == 1

        if deleteAll {
            let deleteOut = GrizzyClawInternalToolStubs.result(
                tool: "delete_all_scheduled_tasks",
                arguments: [:],
                workspaceId: sessionId,
                config: config
            )
            parts.append("[Tool result grizzyclaw.delete_all_scheduled_tasks]\n\(deleteOut)")
            return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
        }

        let selected = selectTasks(tasks, userMessage: userMessage)
        for task in selected {
            let deleteOut = GrizzyClawInternalToolStubs.result(
                tool: "delete_scheduled_task",
                arguments: ["task_id": task.taskId],
                workspaceId: sessionId,
                config: config
            )
            parts.append("[Tool result grizzyclaw.delete_scheduled_task]\n\(deleteOut)")
        }
        return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
    }

    private static func executeRun(
        userMessage: String,
        sessionId: String,
        config: UserConfigSnapshot
    ) async -> String {
        var parts: [String] = []

        let listOut = GrizzyClawInternalToolStubs.result(
            tool: "list_scheduled_tasks",
            arguments: [:],
            workspaceId: sessionId,
            config: config
        )
        parts.append("[Tool result grizzyclaw.list_scheduled_tasks]\n\(listOut)")

        let tasks: [ScheduledTaskRecord]
        do {
            tasks = try ScheduledTasksRepository.load()
        } catch {
            parts.append(
                "[Tool error grizzyclaw.run_scheduled_task]\n"
                    + ToolEnvelope.failure(
                        tool: "grizzyclaw.run_scheduled_task",
                        kind: "load_failed",
                        message: error.localizedDescription
                    )
            )
            return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
        }

        guard !tasks.isEmpty else {
            parts.append(
                "[Tool result grizzyclaw.run_scheduled_task]\n"
                    + ToolEnvelope.failure(
                        tool: "grizzyclaw.run_scheduled_task",
                        kind: "no_tasks",
                        message: "No scheduled tasks in ~/.grizzyclaw/scheduled_tasks.json."
                    )
            )
            return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
        }

        let selected = selectTasks(tasks, userMessage: userMessage)
        for task in selected {
            let runOut = await GrizzyClawInternalToolStubs.resultAsync(
                tool: "run_scheduled_task",
                arguments: ["task_id": task.taskId, "wait": true],
                workspaceId: sessionId,
                config: config
            )
            parts.append("[Tool result grizzyclaw.run_scheduled_task]\n\(runOut)")
        }

        return parts.joined(separator: "\n\n") + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
    }

    private static func selectTasks(_ tasks: [ScheduledTaskRecord], userMessage: String) -> [ScheduledTaskRecord] {
        let lower = userMessage.lowercased()
        if let byId = tasks.first(where: { lower.contains($0.taskId.lowercased()) }) {
            return [byId]
        }
        let nameMatches = tasks.filter { t in
            let n = t.name.lowercased()
            return !n.isEmpty && lower.contains(n)
        }
        if !nameMatches.isEmpty { return nameMatches }

        for kw in ["security", "audit", "backup", "nightly", "report"] where lower.contains(kw) {
            let kwMatches = tasks.filter {
                $0.name.lowercased().contains(kw) || $0.message.lowercased().contains(kw)
            }
            if !kwMatches.isEmpty { return kwMatches }
        }
        return tasks
    }
}
