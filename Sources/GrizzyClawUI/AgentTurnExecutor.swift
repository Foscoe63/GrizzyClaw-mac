import Foundation
import GrizzyClawAgent
import GrizzyClawCore
import GrizzyClawMLX

/// Shared LLM + tool loop for chat, gateway, scheduled, and watcher runs.
@MainActor
public enum AgentTurnExecutor {
    public static func runTurn(
        sessionId: String,
        userId: String,
        userMessage: String,
        userSnap: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        options: AgentTurnOptions = AgentTurnOptions(),
        onAssistantToken: ((String) -> Void)? = nil
    ) async throws -> String {
        let outboundMessage = try PrivacyFilter.applyForSend(
            userMessage,
            settings: Self.privacySettings(from: userSnap),
            logContext: "run_turn_user_message"
        )

        var turns = try SessionPersistence.loadTurns(workspaceId: sessionId, userId: userId)
        turns.append(PersistedChatTurn(role: "user", content: outboundMessage))

        let maxMsgs = workspace.config?.int(forKey: "max_session_messages") ?? userSnap.maxSessionMessages
        var messages = turns.map { ChatMessage(role: ChatMessage.Role(rawValue: $0.role) ?? .user, content: $0.content) }

        try await runToolLoop(
            messages: &messages,
            sessionId: sessionId,
            userId: userId,
            maxMessages: maxMsgs,
            userSnap: userSnap,
            routing: routing,
            secrets: secrets,
            workspace: workspace,
            guiLlmOverride: guiLlmOverride,
            options: options,
            onAssistantToken: onAssistantToken,
            onAssistantMessageUpdated: nil,
            onMessagesUpdate: nil
        )

        if userSnap.sessionPersistence {
            let outTurns = messages.map { PersistedChatTurn(role: $0.role.rawValue, content: $0.content) }
            try SessionPersistence.saveTurns(outTurns, workspaceId: sessionId, userId: userId)
            SessionPersistence.recordSessionFileModificationDate(workspaceId: sessionId, userId: userId)
        }

        return messages.last(where: { $0.role == .assistant })?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Runs the tool loop on an in-memory transcript (Chat tab). Caller owns persistence.
    public static func runTurnOnMessages(
        messages: inout [ChatMessage],
        sessionId: String,
        userId: String = SessionPersistence.defaultUserId,
        userSnap: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord,
        guiLlmOverride: GuiChatPreferences.LLM? = nil,
        options: AgentTurnOptions = AgentTurnOptions(),
        onAssistantToken: ((String) -> Void)? = nil,
        onAssistantMessageUpdated: (() -> Void)? = nil,
        onMessagesUpdate: (([ChatMessage]) -> Void)? = nil
    ) async throws {
        if let idx = messages.lastIndex(where: { $0.role == .user }) {
            let outbound = try PrivacyFilter.applyForSend(
                messages[idx].content,
                settings: Self.privacySettings(from: userSnap),
                logContext: "chat_user_message"
            )
            if outbound != messages[idx].content {
                messages[idx].content = outbound
                onMessagesUpdate?(messages)
            }
        }

        let maxMsgs = workspace.config?.int(forKey: "max_session_messages") ?? userSnap.maxSessionMessages
        try await runToolLoop(
            messages: &messages,
            sessionId: sessionId,
            userId: userId,
            maxMessages: maxMsgs,
            userSnap: userSnap,
            routing: routing,
            secrets: secrets,
            workspace: workspace,
            guiLlmOverride: guiLlmOverride,
            options: options,
            onAssistantToken: onAssistantToken,
            onAssistantMessageUpdated: onAssistantMessageUpdated,
            onMessagesUpdate: onMessagesUpdate
        )
    }

    private static func runToolLoop(
        messages: inout [ChatMessage],
        sessionId: String,
        userId: String,
        maxMessages: Int,
        userSnap: UserConfigSnapshot,
        routing: RoutingExtras,
        secrets: UserConfigSecrets,
        workspace: WorkspaceRecord,
        guiLlmOverride: GuiChatPreferences.LLM?,
        options: AgentTurnOptions,
        onAssistantToken: ((String) -> Void)?,
        onAssistantMessageUpdated: (() -> Void)?,
        onMessagesUpdate: (([ChatMessage]) -> Void)?
    ) async throws {
        var disc = options.toolGating?.lastDiscovery?.mergingPythonInternalTools()
        if disc == nil {
            if let d = try? await MCPToolsDiscovery.discover(mcpServersFile: userSnap.mcpServersFile) {
                disc = d.mergingPythonInternalTools()
                options.toolGating?.applyDiscovery(d)
            }
        }

        let allowPairs = workspace.config?.mcpToolAllowlistPairs(forKey: "mcp_tool_allowlist") ?? []
        let filtered = (disc ?? MCPToolsDiscoveryResult(servers: [:], errorMessage: nil))
            .mergingPythonInternalTools()
            .filteredByWorkspaceAllowlist(allowPairs)

        let lastUserMessage = messages.last(where: { $0.role == .user })?
            .content
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let mcpSuffix = MCPSystemPromptAugmentor.mcpSuffix(discovery: filtered) { srv, tool in
            options.toolGating?.isToolOn(server: srv, tool: tool) ?? true
        }
        let skillSuffix = SkillPromptAugmentor.skillsSuffix(
            enabledSkillIDs: ClawHubSkillResolver.resolvedSkillIDs(user: userSnap, workspace: workspace)
        )
        let canvasSuffix = CanvasPromptAugmentor.suffix()
        let memorySuffix = MemoryPromptAugmentor.suffix(
            userId: userId,
            workspace: workspace,
            query: lastUserMessage
        )
        let suffixParts = [mcpSuffix, skillSuffix, canvasSuffix, memorySuffix, options.extraSystemPromptSuffix ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let systemPromptSuffix: String? = suffixParts.isEmpty ? nil : suffixParts.joined(separator: "\n\n")

        let resolved = try ChatParameterResolver.resolve(
            user: userSnap,
            routing: routing,
            secrets: secrets,
            workspace: workspace,
            guiLlmOverride: guiLlmOverride,
            systemPromptSuffix: systemPromptSuffix
        )

        var didDirectSchedulerRun = false
        var didDirectSchedulerDelete = false
        if SchedulerChatDirectActions.shouldHandleDelete(userMessage: lastUserMessage),
           let direct = await SchedulerChatDirectActions.executeIfNeeded(
               userMessage: lastUserMessage,
               sessionId: sessionId,
               config: userSnap
           )
        {
            didDirectSchedulerDelete = true
            messages.append(ChatMessage(role: .assistant, content: "Deleting scheduled task(s) now."))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
            messages.append(ChatMessage(role: .tool, content: direct))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
        } else if SchedulerChatDirectActions.shouldHandleRun(userMessage: lastUserMessage),
           let direct = await SchedulerChatDirectActions.executeIfNeeded(
               userMessage: lastUserMessage,
               sessionId: sessionId,
               config: userSnap
           )
        {
            didDirectSchedulerRun = true
            messages.append(ChatMessage(role: .assistant, content: "Running scheduled task(s) now."))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
            messages.append(ChatMessage(role: .tool, content: direct))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
        }

        var toolRound = 0
        while toolRound < options.maxToolRounds {
            toolRound += 1
            let trimmed = SessionTrim.trim(messages, maxMessages: maxMessages)
            messages.append(ChatMessage(role: .assistant, content: ""))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
            guard let assistantIndex = messages.indices.last else { break }

            let stream = stream(for: resolved, conversation: trimmed)
            var assistantText = ""
            for try await piece in stream {
                if Task.isCancelled { break }
                assistantText += piece
                messages[assistantIndex].content = assistantText
                onAssistantToken?(piece)
                onMessagesUpdate?(messages)
            }

            let assistantSnapshot = assistantText
            let jsonBodies = await Task.detached(priority: .userInitiated) { @Sendable in
                ToolCallCommandParsing.findToolCallJsonObjects(in: assistantSnapshot)
            }.value
            messages[assistantIndex].content = await Task.detached(priority: .userInitiated) { @Sendable in
                CanvasExtraction.stripMLXChannelFormat(
                    ToolCallCommandParsing.stripToolCallBlocks(assistantSnapshot)
                )
            }.value
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)

            if jsonBodies.isEmpty {
                if !didDirectSchedulerRun, !didDirectSchedulerDelete,
                   let direct = await SchedulerChatDirectActions.executeIfNeeded(
                       userMessage: lastUserMessage,
                       assistantText: assistantSnapshot,
                       sessionId: sessionId,
                       config: userSnap
                   )
                {
                    if SchedulerChatDirectActions.shouldHandleDelete(userMessage: lastUserMessage)
                        || SchedulerChatDirectActions.shouldInferDeleteFromAssistant(
                            assistantSnapshot,
                            userMessage: lastUserMessage
                        )
                    {
                        didDirectSchedulerDelete = true
                    } else {
                        didDirectSchedulerRun = true
                    }
                    messages.append(ChatMessage(role: .tool, content: direct))
                    onAssistantMessageUpdated?()
                    onMessagesUpdate?(messages)
                    continue
                }
                if ToolCallCommandParsing.looksLikeToolCallAttempt(in: assistantSnapshot) {
                    let hint =
                        "[Tool result grizzyclaw.tool_format]\n"
                        + "**Tool call was not executed.** GrizzyClaw only runs tools emitted as plain text:\n"
                        + "TOOL_CALL = { \"mcp\": \"server_name\", \"tool\": \"tool_name\", \"arguments\": { ... } }\n"
                        + "Do NOT use `<tool_call>` XML tags or empty tool-call placeholders. "
                        + "Put the full JSON object on one line with valid \"arguments\": { ... }. "
                        + "Retry immediately with a correct TOOL_CALL."
                    messages.append(ChatMessage(role: .tool, content: hint + McpToolTranscriptFormatting.llmFollowUpInstructionSuffix))
                    onAssistantMessageUpdated?()
                    onMessagesUpdate?(messages)
                    continue
                }
                break
            }

            var parts: [String] = []
            for body in jsonBodies {
                guard let obj = ToolCallCommandParsing.parseToolCallPayload(body) else { continue }
                let mcpName = ToolCallCommandParsing.normalizeMcpIdentifier(
                    ((obj["mcp"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
                var toolName = ToolCallCommandParsing.normalizeMcpIdentifier(
                    ((obj["tool"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                )
                if toolName.isEmpty, !mcpName.isEmpty {
                    let toolList = options.toolGating?.lastDiscovery?.mergingPythonInternalTools().servers[mcpName] ?? []
                    if toolList.count == 1 {
                        toolName = toolList[0].name
                    }
                }
                var args = obj["arguments"] as? [String: Any] ?? [:]
                if args.isEmpty, toolName.lowercased().contains("search"),
                   let q = heuristicSearchQuery(from: messages)
                {
                    args = ["query": q]
                }
                if mcpName.isEmpty || toolName.isEmpty { continue }

                let (canonMcp, canonTool) = options.toolGating?.resolvedMcpToolPair(modelMcp: mcpName, modelTool: toolName)
                    ?? (mcpName, toolName)
                let merged = options.toolGating?.lastDiscovery?.mergingPythonInternalTools()

                if !ToolCallValidation.isKnownTool(server: canonMcp, tool: canonTool, discovery: merged) {
                    parts.append(
                        "[Tool result \(canonMcp).\(canonTool)]\n"
                            + ToolCallValidation.invalidToolMessage(
                                requestedServer: canonMcp,
                                requestedTool: canonTool,
                                discovery: merged
                            )
                    )
                    continue
                }

                if let gating = options.toolGating, !gating.isToolOn(server: mcpName, tool: toolName) {
                    parts.append(AgentToolGatingMessages.disabledToolResult(canonMcp: canonMcp, canonTool: canonTool))
                    continue
                }

                if canonMcp == "grizzyclaw" {
                    let r = await GrizzyClawInternalToolStubs.resultAsync(
                        tool: canonTool,
                        arguments: args,
                        workspaceId: sessionId,
                        config: userSnap
                    )
                    parts.append("[Tool result \(canonMcp).\(canonTool)]\n\(r)")
                    continue
                }

                let bundledServer: String
                let bundledTool: String
                if canonMcp == GrizzyClawAirFirstPartyToolCatalog.airServerName,
                    let delegated = GrizzyClawAirFirstPartyToolCatalog.osaurusDelegation(server: canonMcp, tool: canonTool)
                {
                    bundledServer = delegated.0
                    bundledTool = delegated.1
                } else {
                    bundledServer = canonMcp
                    bundledTool = canonTool
                }

                if let bundled = await OsaurusBundledPluginToolHandlers.bundledResultIfApplicableFromMainActor(
                    server: bundledServer,
                    tool: bundledTool,
                    arguments: args
                ) {
                    parts.append("[Tool result \(canonMcp).\(canonTool)]\n\(bundled)")
                    continue
                }

                do {
                    let r = try await MCPToolCaller.call(
                        mcpServersFile: userSnap.mcpServersFile,
                        mcpServer: canonMcp,
                        tool: canonTool,
                        arguments: args
                    )
                    parts.append("[Tool result \(canonMcp).\(canonTool)]\n\(r)")
                } catch {
                    parts.append("[Tool error \(canonMcp).\(canonTool)]\n\(error.localizedDescription)")
                }
            }

            if parts.isEmpty { break }
            var toolUserMsg = parts.joined(separator: "\n\n")
            toolUserMsg += McpToolTranscriptFormatting.llmFollowUpInstructionSuffix
            messages.append(ChatMessage(role: .tool, content: toolUserMsg))
            onAssistantMessageUpdated?()
            onMessagesUpdate?(messages)
        }
    }

    private static func heuristicSearchQuery(from messages: [ChatMessage]) -> String? {
        let users = messages.filter { $0.role == .user }
        let pick = users.reversed().first(where: { !$0.content.hasPrefix("[Tool output]") }) ?? users.last
        let t = pick?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? nil : t
    }

    private static func stream(
        for resolved: ResolvedLLMStreamRequest,
        conversation: [ChatMessage]
    ) -> AsyncThrowingStream<String, Error> {
        switch resolved {
        case .openAICompatible(let p):
            return OpenAICompatibleStreamClient.stream(parameters: p, conversation: conversation)
        case .anthropic(let p):
            return AnthropicStreamClient.stream(parameters: p, conversation: conversation)
        case .lmStudioV1(let p):
            return LMStudioV1StreamClient.stream(parameters: p, conversation: conversation)
        case .mlx(let p):
            return MLXStreamClient.stream(parameters: p, conversation: conversation)
        }
    }

    private static func privacySettings(from snap: UserConfigSnapshot) -> PrivacyFilterSettings {
        PrivacyFilterSettings(
            enabled: snap.privacyFilterEnabled,
            redactBeforeCloudSend: snap.privacyFilterRedactBeforeCloudSend,
            failClosed: snap.privacyFilterFailClosed
        )
    }
}
